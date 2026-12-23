import Foundation
import Testing
@testable import Pr0gramm

@Suite("Ungelesen-Zähler")
struct InboxUnreadCountsTests {
    @Test func totalAddsUpEveryKind() {
        let counts = InboxUnreadCounts(InboxCounts(
            comments: 2, mentions: 1, messages: 3, notifications: 4, follows: 5, digests: 9
        ))
        #expect(counts.total == 15)
    }

    @Test func missingOrNegativeValuesCountAsZero() {
        #expect(InboxUnreadCounts(nil) == .none)
        let counts = InboxUnreadCounts(InboxCounts(
            comments: nil, mentions: nil, messages: -1, notifications: 1, follows: nil, digests: nil
        ))
        #expect(counts.total == 1)
    }

    @Test func followIsReportedUnderTheNameTheServerExpects() {
        #expect(InboxReadType(messageType: "follow")?.rawValue == "follows")
        #expect(InboxReadType(messageType: "follows")?.rawValue == "follows")
        #expect(InboxReadType(messageType: "Comment") == .comment)
        #expect(InboxReadType(messageType: "unknown") == nil)
    }
}

@MainActor
@Suite("Zähler nach dem Ansehen", .serialized)
final class UnreadCountSyncTests {
    private var authService: AuthService?

    deinit { ServerStub.uninstall() }

    /// Logs in against the stub and waits until the initial sync has arrived.
    func logIn(_ state: ServerStub.State) async throws -> AuthService {
        ServerStub.install(state)
        let authService = AuthService(appSettings: AppSettings())
        self.authService = authService
        authService.userNonce = "test-nonce"
        authService.isLoggedIn = true
        try await wait { authService.unreadInboxTotal == state.unreadComments + state.unreadNotifications + state.unreadMessages }
        return authService
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(condition())
    }

    @Test func disappearsWhenTheServerMarkedTheMessagesAsRead() async throws {
        let authService = try await logIn(.init(unreadComments: 2))
        #expect(authService.unreadInboxTotal == 2)

        ServerStub.install(.init(unreadComments: 0))
        await authService.inboxMessagesWereShown([.init(type: .comment, messageID: 1)]) { $0.comments }

        #expect(authService.unreadInboxTotal == 0)
        #expect(ServerStub.current.readReceipts.isEmpty)
        authService.isLoggedIn = false
    }

    @Test func shownMessagesAreReportedWhenTheServerStillCountsThem() async throws {
        let authService = try await logIn(.init(unreadComments: 2))

        await authService.inboxMessagesWereShown([
            .init(type: .comment, messageID: 11),
            .init(type: .comment, messageID: 12)
        ]) { $0.comments }

        #expect(ServerStub.current.readReceipts == ["comment:11", "comment:12"])
        #expect(authService.unreadInboxTotal == 0)
        authService.isLoggedIn = false
    }

    @Test func otherKindsStayUnread() async throws {
        let authService = try await logIn(.init(unreadComments: 1, unreadNotifications: 1))

        await authService.inboxMessagesWereShown([.init(type: .comment, messageID: 11)]) { $0.comments }

        #expect(authService.unreadCommentCount == 0)
        #expect(authService.unreadSystemNotificationCount == 1)
        authService.isLoggedIn = false
    }

    @Test func countStaysHonestWhenMarkingFails() async throws {
        let authService = try await logIn(.init(unreadComments: 1, acceptsReadReceipts: false))
        await authService.inboxMessagesWereShown([.init(type: .comment, messageID: 11)]) { $0.comments }
        #expect(authService.unreadCommentCount == 1)
        authService.isLoggedIn = false
    }

    @Test func slowOldResponseDoesNotBringTheCountBack() async throws {
        let authService = try await logIn(.init(unreadComments: 3))
        // The first request answers last and still reports the old count.
        ServerStub.install(.init(unreadComments: 0, syncDelays: [0: 0.6], syncUnreadComments: [0: 3]))

        async let slow: Void = authService.fetchUnreadCounts()
        try await wait { ServerStub.current.syncCount == 1 }
        await authService.fetchUnreadCounts()
        #expect(authService.unreadInboxTotal == 0)

        await slow
        #expect(authService.unreadInboxTotal == 0)
        authService.isLoggedIn = false
    }

    @Test func logoutClearsTheCount() async throws {
        let authService = try await logIn(.init(unreadMessages: 4))
        authService.isLoggedIn = false
        #expect(authService.unreadInboxTotal == 0)
    }
}
