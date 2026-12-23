import Foundation
import Testing
@testable import Pr0gramm

@Suite("Inhalt einer Nachricht")
struct ConversationMessageContentTests {
    @Test func postLinkAloneBecomesACard() {
        let content = ConversationMessageContent(" https://pr0gramm.com/top/7246356 ")
        #expect(content.postLink?.itemID == 7246356)
        #expect(content.text == nil)
    }

    @Test func textAroundAPostLinkIsKept() {
        let content = ConversationMessageContent("Schau mal https://pr0gramm.com/new/42:comment7")
        #expect(content.postLink == .init(itemID: 42, commentID: 7))
        #expect(content.text == "Schau mal https://pr0gramm.com/new/42:comment7")
    }

    @Test func otherLinksStayText() {
        let content = ConversationMessageContent("https://example.com/top/42")
        #expect(content.postLink == nil)
        #expect(content.text == "https://example.com/top/42")
    }

    @Test func onlyAFewEmojisAreShownLarge() {
        #expect(ConversationMessageContent("😅").isEmojiOnly)
        #expect(ConversationMessageContent("👨‍👩‍👧 ❤️").isEmojiOnly)
        #expect(!ConversationMessageContent("😅😅😅😅😅").isEmojiOnly)
        #expect(!ConversationMessageContent("Haha 😅").isEmojiOnly)
        #expect(!ConversationMessageContent("12").isEmojiOnly)
        #expect(!ConversationMessageContent("").isEmojiOnly)
    }
}

// Part of the serialized suite, because all tests with a server share `ServerStub`.
extension UnreadCountSyncTests {
    private var firstMessage: PrivateMessage {
        PrivateMessage(id: 1, created: 1000, mark: 1, message: "Hallo", name: "anna", read: 1, sent: 0)
    }

    @Test func sentMessageIsReplacedByTheOneFromTheServer() async throws {
        let authService = try await logIn(.init(conversation: [firstMessage]))
        let model = ConversationModel(partnerName: "anna")
        await model.refresh(using: authService)

        await model.send("  Na du  ", using: authService)

        #expect(model.messages.map(\.id) == [1, 2])
        #expect(model.messages.last?.message == "Na du")
        #expect(model.deliveries.isEmpty)
        authService.isLoggedIn = false
    }

    @Test func failedMessageStaysAndCanBeSentAgain() async throws {
        let authService = try await logIn(.init(conversation: [firstMessage], acceptsMessages: false))
        let model = ConversationModel(partnerName: "anna")
        await model.refresh(using: authService)

        await model.send("Wichtig", using: authService)
        let failed = try #require(model.messages.last)
        #expect(failed.message == "Wichtig")
        guard case .failed = model.deliveries[failed.id] else {
            Issue.record("The message should be marked as failed")
            return
        }

        // Loading again must not throw the unsent message away.
        await model.refresh(using: authService)
        #expect(model.messages.map(\.id) == [1, failed.id])

        ServerStub.install(.init(conversation: [firstMessage]))
        await model.retry(failed.id, using: authService)
        #expect(model.messages.map(\.id) == [1, 2])
        #expect(model.deliveries.isEmpty)
        authService.isLoggedIn = false
    }

    @Test func failedMessageCanBeDiscarded() async throws {
        let authService = try await logIn(.init(conversation: [firstMessage], acceptsMessages: false))
        let model = ConversationModel(partnerName: "anna")
        await model.refresh(using: authService)
        await model.send("Weg damit", using: authService)

        model.discard(try #require(model.messages.last).id)

        #expect(model.messages.map(\.id) == [1])
        #expect(model.deliveries.isEmpty)
        authService.isLoggedIn = false
    }
}
