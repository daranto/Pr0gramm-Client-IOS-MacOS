// Pr0gramm/Pr0gramm/Features/Views/Inbox/ConversationModel.swift

import Foundation
import os

/// Loads and sends the messages of one private conversation.
@Observable
@MainActor
final class ConversationModel {
    enum Delivery: Equatable {
        case sending
        case failed(String)
    }

    enum LinkedPost {
        case loading
        case loaded(Item)
        /// The post does not match the active content filters.
        case filtered
        case unavailable
    }

    let partnerName: String

    /// From oldest to newest, including messages that are still being sent.
    private(set) var messages: [PrivateMessage] = []
    private(set) var partner: InboxConversationUser?
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    private(set) var canLoadMore = false
    private(set) var deliveries: [Int: Delivery] = [:]
    private(set) var linkedPosts: [Int: LinkedPost] = [:]
    var errorMessage: String?

    private var isLoadingMore = false
    /// Unsent messages get negative IDs, which the server never uses.
    private var nextLocalID = -1
    private let apiService = APIService()
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "ConversationModel")

    init(partnerName: String) {
        self.partnerName = partnerName
    }

    var displayName: String { partner?.name ?? partnerName }

    /// Explains why this user cannot be written to. Nil when they can.
    var sendingObstacle: String? {
        guard let partner else { return nil }
        if partner.blocked { return "\(partner.name) ist blockiert." }
        if !partner.canReceiveMessages { return "\(partner.name) empfängt keine Nachrichten." }
        return nil
    }

    // MARK: - Loading

    func refresh(using authService: AuthService) async {
        guard authService.isLoggedIn else {
            errorMessage = "Bitte melde dich an."
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let response = try await apiService.fetchInboxMessagesWithUser(username: partnerName)
            let hadOlderMessages = messages.contains { $0.id > 0 }
            merge(response.messages)
            partner = response.with
            // A refresh only knows about the newest messages, not about the older ones already loaded.
            if !hadOlderMessages { canLoadMore = !response.atEnd }
            hasLoaded = true
            errorMessage = nil
            await reportShown(response.messages, using: authService)
        } catch {
            await handle(error, using: authService)
        }
    }

    func loadOlder(using authService: AuthService) async {
        guard authService.isLoggedIn, canLoadMore, !isLoadingMore,
              let oldest = messages.first(where: { $0.id > 0 }) else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let response = try await apiService.fetchInboxMessagesWithUser(username: partnerName, older: oldest.created)
            let knownIDs = Set(messages.map(\.id))
            let hasNewMessages = response.messages.contains { !knownIDs.contains($0.id) }
            merge(response.messages)
            canLoadMore = !response.atEnd && hasNewMessages
        } catch {
            await handle(error, using: authService)
        }
    }

    private func merge(_ loaded: [PrivateMessage]) {
        var byID = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        for message in loaded { byID[message.id] = message }
        messages = byID.values.sorted {
            // Unsent messages stay at the bottom, whatever the clock of this device says.
            if ($0.id < 0) != ($1.id < 0) { return $1.id < 0 }
            if $0.id < 0 { return $0.id > $1.id }
            return ($0.created, $0.id) < ($1.created, $1.id)
        }
    }

    /// Clears the badge once the conversation is on screen.
    private func reportShown(_ shown: [PrivateMessage], using authService: AuthService) async {
        let receipts = shown
            .filter { $0.read == 0 && $0.sent == 0 }
            .map { InboxReadReceipt(type: .message, messageID: $0.id) }
        // Other conversations may hold unread messages too, so only unread messages from this one count here.
        await authService.inboxMessagesWereShown(receipts) { $0.privateMessages }
    }

    // MARK: - Sending

    /// Shows the message at once and delivers it afterwards.
    func send(_ text: String, using authService: AuthService) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let message = PrivateMessage(
            id: nextLocalID, created: Int(Date().timeIntervalSince1970), mark: 0,
            message: text, name: partnerName, read: 1, sent: 1
        )
        nextLocalID -= 1
        messages.append(message)
        await deliver(message, using: authService)
    }

    func retry(_ messageID: Int, using authService: AuthService) async {
        guard case .failed = deliveries[messageID], let message = messages.first(where: { $0.id == messageID }) else { return }
        await deliver(message, using: authService)
    }

    func discard(_ messageID: Int) {
        guard case .failed = deliveries[messageID] else { return }
        messages.removeAll { $0.id == messageID }
        deliveries[messageID] = nil
    }

    private func deliver(_ message: PrivateMessage, using authService: AuthService) async {
        guard authService.isLoggedIn, let nonce = authService.userNonce else {
            deliveries[message.id] = .failed("Bitte melde dich an.")
            return
        }
        deliveries[message.id] = .sending

        do {
            let response = try await apiService.postPrivateMessage(to: partnerName, messageText: message.message ?? "", nonce: nonce)
            guard response.success else {
                deliveries[message.id] = .failed("Der Server hat die Nachricht abgelehnt.")
                return
            }
            messages.removeAll { $0.id == message.id }
            deliveries[message.id] = nil
            merge(response.messages)
            hasLoaded = true
            // The answer to a message may arrive together with its delivery.
            if response.messages.contains(where: { $0.read == 0 && $0.sent == 0 }) {
                await reportShown(response.messages, using: authService)
            }
        } catch {
            Self.logger.error("Failed to send message: \(error.localizedDescription)")
            deliveries[message.id] = .failed(error.localizedDescription)
            if isAuthenticationError(error) { await authService.logout() }
        }
    }

    // MARK: - Linked posts

    func loadPost(_ itemID: Int, flags: Int) async {
        switch linkedPosts[itemID] {
        case .loading, .loaded, .filtered: return
        case .unavailable, nil: break
        }
        linkedPosts[itemID] = .loading
        do {
            if let item = try await apiService.fetchItem(id: itemID, flags: flags) {
                // The API may return items outside the requested flags.
                linkedPosts[itemID] = item.flags & flags != 0 ? .loaded(item) : .filtered
            } else {
                linkedPosts[itemID] = .filtered
            }
        } catch {
            linkedPosts[itemID] = error is CancellationError || (error as? URLError)?.code == .cancelled ? nil : .unavailable
        }
    }

    // MARK: - Errors

    private func isAuthenticationError(_ error: Error) -> Bool {
        (error as? URLError)?.code == .userAuthenticationRequired
    }

    private func handle(_ error: Error, using authService: AuthService) async {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        Self.logger.error("Failed to load conversation: \(error.localizedDescription)")
        if isAuthenticationError(error) {
            errorMessage = "Deine Sitzung ist abgelaufen."
            messages = []
            canLoadMore = false
            await authService.logout()
        } else {
            errorMessage = error.localizedDescription
        }
    }
}
