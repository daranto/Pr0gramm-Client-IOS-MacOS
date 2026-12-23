// Pr0gramm/Pr0gramm/Features/Views/Inbox/InboxView.swift

import SwiftUI
import os

struct InboxView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AuthService.self) private var authService

    @State private var selectedMessageType: InboxViewMessageType = .comments

    @State private var messages: [InboxMessage] = []
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var canLoadMore = true
    @State private var isLoadingMore = false

    @Environment(\.dismiss) private var dismiss

    @State private var conversations: [InboxConversation] = []
    @State private var isLoadingConversations = false
    @State private var conversationsError: String?

    /// The list that is on screen. Coming back from a post must not throw it away.
    @State private var loadedList: ListKey?

    @State private var navigationTargetId: Int?
    @State private var previewLinkTargetFromMessage: PreviewLinkTarget?
    @State private var selectedSystemNotification: InboxMessage?
    @State private var itemNavigationValue: ItemNavigationValue?
    @State private var conversationNavigationValue: ConversationNavigationValue?
    @State private var profileNavigationValue: ProfileNavigationValue?
    @State private var isAskingForRecipient = false
    @State private var newRecipientName = ""

    @State private var playerManager = VideoPlayerManager()

    private let apiService = APIService()
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "InboxView")
    private static let maxReadReceipts = 50

    /// Parameter to control whether to embed in NavigationStack
    let embedInNavigationStack: Bool

    init(embedInNavigationStack: Bool = true) {
        self.embedInNavigationStack = embedInNavigationStack
    }

    private struct ListKey: Hashable {
        let isLoggedIn: Bool
        let type: InboxViewMessageType
    }

    private var listKey: ListKey {
        ListKey(isLoggedIn: authService.isLoggedIn, type: selectedMessageType)
    }

    var body: some View {
        if embedInNavigationStack {
            NavigationStack { content }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            InboxTypeBar(selection: $selectedMessageType, counts: authService.unreadCounts)
            list
        }
        .navigationTitle("Nachrichten")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Without its own navigation stack the inbox is not a sheet and has a back button.
            if embedInNavigationStack {
                SheetDoneButton { dismiss() }
            }
            if selectedMessageType == .privateMessages, authService.isLoggedIn {
                ToolbarItem(placement: embedInNavigationStack ? .topBarLeading : .primaryAction) {
                    Button("Neue Nachricht", systemImage: "square.and.pencil") {
                        newRecipientName = ""
                        isAskingForRecipient = true
                    }
                }
            }
        }
        .alert("Neue Nachricht", isPresented: $isAskingForRecipient) {
            TextField("Nutzername", text: $newRecipientName)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Abbrechen", role: .cancel) {}
            Button("Weiter", action: startConversation)
        } message: {
            Text("An wen möchtest du schreiben?")
        }
        .task { playerManager.configure(settings: settings) }
        .task(id: listKey) { await showList(for: listKey) }
        .environment(\.openURL, OpenURLAction { url in
            guard let (itemID, commentID) = Pr0grammLinkParser.parse(url: url) else { return .systemAction }
            previewLinkTargetFromMessage = PreviewLinkTarget(itemID: itemID, commentID: commentID)
            return .handled
        })
        .navigationDestination(item: $itemNavigationValue) { value in
            PagedDetailViewWrapperForItem(
                item: value.item,
                playerManager: playerManager,
                targetCommentID: value.targetCommentID
            )
            .environment(settings)
            .environment(authService)
        }
        .navigationDestination(item: $profileNavigationValue) { value in
            UserProfileSheetView(username: value.username)
                .environment(settings)
                .environment(authService)
                .environment(playerManager)
        }
        .navigationDestination(item: $conversationNavigationValue) { value in
            ConversationDetailView(partnerUsername: value.conversationPartnerName)
                .environment(settings)
                .environment(authService)
                .environment(playerManager)
        }
        .sheet(item: $previewLinkTargetFromMessage) { target in
            LinkedItemPreviewView(itemID: target.itemID, targetCommentID: target.commentID)
                .environment(settings)
                .environment(authService)
        }
        .sheet(item: $selectedSystemNotification) { notification in
            NavigationStack {
                SystemNotificationDetailView(message: notification)
                    .toolbar {
                        SheetDoneButton { selectedSystemNotification = nil }
                    }
            }
        }
        .overlay {
            if navigationTargetId != nil {
                ProgressView("Post wird geladen …")
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
                    .shadow(radius: 5)
            }
        }
    }

    private func startConversation() {
        var name = newRecipientName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("@") { name.removeFirst() }
        guard !name.isEmpty else { return }
        conversationNavigationValue = ConversationNavigationValue(conversationPartnerName: name)
    }

    // MARK: - Lists

    @ViewBuilder
    private var list: some View {
        if selectedMessageType == .privateMessages {
            ConversationsListView(
                conversations: conversations,
                isLoading: isLoadingConversations,
                errorMessage: $conversationsError,
                onRefresh: { await refresh() },
                onSelectConversation: {
                    conversationNavigationValue = ConversationNavigationValue(conversationPartnerName: $0)
                }
            )
        } else {
            messageList
        }
    }

    private var messageList: some View {
        List {
            if let errorMessage, !messages.isEmpty {
                InboxErrorBanner(message: errorMessage) { self.errorMessage = nil }
                    .listRowSeparator(.hidden)
            }

            ForEach(InboxDateSection.grouped(messages), id: \.section) { group in
                Section(group.section.title) {
                    ForEach(group.messages) { message in
                        row(for: message)
                    }
                }
            }

            if isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .refreshable { await refresh() }
        .overlay {
            if messages.isEmpty {
                messageListPlaceholder
            }
        }
    }

    private func row(for message: InboxMessage) -> some View {
        Button {
            Task { await handleMessageTap(message) }
        } label: {
            InboxMessageRow(message: message)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(message.read == 0 ? Color.accentColor.opacity(0.08) : Color.clear)
        .onAppear {
            guard messages.suffix(5).contains(where: { $0.id == message.id }) else { return }
            Task { await loadMoreMessages() }
        }
    }

    @ViewBuilder
    private var messageListPlaceholder: some View {
        if let errorMessage {
            ContentUnavailableView {
                Label("Das hat nicht geklappt", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                if authService.isLoggedIn {
                    Button("Erneut versuchen") { Task { await refresh() } }
                }
            }
        } else if isLoading || loadedList != listKey {
            ProgressView("Lade Nachrichten …")
        } else {
            ContentUnavailableView(
                selectedMessageType.emptyTitle,
                systemImage: selectedMessageType.systemImage,
                description: Text(selectedMessageType.emptyDescription)
            )
        }
    }

    // MARK: - Loading

    /// Runs when the inbox appears, when the kind of message changes, and after coming back from a detail view.
    private func showList(for key: ListKey) async {
        guard key.isLoggedIn else {
            messages = []
            conversations = []
            loadedList = nil
            errorMessage = "Bitte melde dich an, um deine Nachrichten zu sehen."
            conversationsError = errorMessage
            return
        }

        if loadedList == key, key.type != .privateMessages {
            await authService.fetchUnreadCounts()
            return
        }
        if loadedList != key {
            messages = []
            errorMessage = nil
            conversationsError = nil
        }
        // Conversations reload every time, because reading one changes its unread count.
        await load(key)
    }

    private func refresh() async {
        guard authService.isLoggedIn else { return }
        let key = listKey
        // Pull to refresh cancels its task as soon as the list redraws. The request must survive that.
        await Task { await load(key) }.value
    }

    private func load(_ key: ListKey) async {
        if key.type == .privateMessages {
            await loadConversations(key)
        } else {
            await loadMessages(key)
        }
    }

    private func loadMessages(_ key: ListKey) async {
        isLoading = true
        defer { if key == listKey { isLoading = false } }

        do {
            let response = try await fetchMessages(of: key.type, older: nil)
            guard key == listKey else { return }
            messages = response.messages.sorted { $0.created > $1.created }
            canLoadMore = !response.atEnd
            errorMessage = nil
            loadedList = key
            await reportShown(response.messages, of: key.type)
        } catch {
            guard key == listKey, !isCancellation(error) else { return }
            errorMessage = await message(for: error)
        }
    }

    private func loadMoreMessages() async {
        let key = listKey
        guard key.isLoggedIn, loadedList == key, canLoadMore, !isLoadingMore, !isLoading,
              let oldest = messages.last?.created else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let response = try await fetchMessages(of: key.type, older: oldest)
            guard key == listKey else { return }
            let knownIDs = Set(messages.map(\.id))
            messages += response.messages
                .filter { !knownIDs.contains($0.id) }
                .sorted { $0.created > $1.created }
            canLoadMore = !response.atEnd && !response.messages.isEmpty
            if response.messages.contains(where: { $0.read == 0 }) {
                await reportShown(response.messages, of: key.type)
            }
        } catch {
            guard key == listKey, !isCancellation(error) else { return }
            errorMessage = await message(for: error)
            canLoadMore = false
        }
    }

    private func loadConversations(_ key: ListKey) async {
        isLoadingConversations = true
        defer { isLoadingConversations = false }

        do {
            let response = try await apiService.fetchInboxConversations()
            guard key == listKey else { return }
            conversations = response.conversations.sorted { $0.lastMessage > $1.lastMessage }
            conversationsError = nil
            loadedList = key
            // The list alone marks nothing as read. That happens when a conversation is opened.
            await authService.fetchUnreadCounts()
        } catch {
            guard key == listKey, !isCancellation(error) else { return }
            conversationsError = await message(for: error)
        }
    }

    private func fetchMessages(of type: InboxViewMessageType, older: Int?) async throws -> InboxResponse {
        switch type {
        case .comments: try await apiService.fetchInboxCommentsApi(older: older)
        case .stelzes: try await apiService.fetchInboxFollowsApi(older: older)
        case .notifications: try await apiService.fetchInboxNotificationsApi(older: older)
        case .privateMessages: throw URLError(.unsupportedURL)
        }
    }

    /// Clears the badge for messages that are now visible. Must run after the messages have arrived,
    /// because the server counts them as unread until then.
    private func reportShown(_ shown: [InboxMessage], of type: InboxViewMessageType) async {
        let receipts = shown
            .filter { $0.read == 0 }
            .prefix(Self.maxReadReceipts)
            .compactMap { message in
                InboxReadType(messageType: message.type).map { InboxReadReceipt(type: $0, messageID: message.id) }
            }
        await authService.inboxMessagesWereShown(receipts) { type.unreadCount(in: $0) }
    }

    private func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private func message(for error: Error) async -> String {
        Self.logger.error("Inbox request failed: \(error.localizedDescription)")
        guard (error as? URLError)?.code == .userAuthenticationRequired else { return error.localizedDescription }
        await authService.logout()
        return "Deine Sitzung ist abgelaufen. Bitte melde dich neu an."
    }

    // MARK: - Navigation

    private func handleMessageTap(_ message: InboxMessage) async {
        guard navigationTargetId == nil else { return }
        errorMessage = nil

        switch InboxReadType(messageType: message.type) {
        case .comment:
            guard let itemID = message.itemId else { return }
            await openItem(itemID, targetCommentID: message.id)
        case .follows:
            if let itemID = message.itemId {
                await openItem(itemID, targetCommentID: nil)
            } else if let name = message.name, !name.isEmpty {
                profileNavigationValue = ProfileNavigationValue(username: name)
            }
        case .message:
            if let name = message.name, !name.isEmpty {
                conversationNavigationValue = ConversationNavigationValue(conversationPartnerName: name)
            }
        case .notification:
            selectedSystemNotification = message
        case nil:
            Self.logger.warning("Tapped on message with unhandled type '\(message.type ?? "nil")'.")
        }
    }

    private func openItem(_ id: Int, targetCommentID: Int?) async {
        navigationTargetId = id
        defer { navigationTargetId = nil }

        do {
            if let item = try await apiService.fetchItem(id: id, flags: 31) {
                itemNavigationValue = ItemNavigationValue(item: item, targetCommentID: targetCommentID)
            } else {
                errorMessage = "Post \(id) konnte nicht geladen werden oder entspricht nicht den Filtern."
            }
        } catch {
            guard !isCancellation(error) else { return }
            errorMessage = "Post \(id) konnte nicht geladen werden: \(error.localizedDescription)"
        }
    }
}

struct InboxErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Fehler ausblenden", systemImage: "xmark.circle.fill", action: onDismiss)
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 12))
    }
}
