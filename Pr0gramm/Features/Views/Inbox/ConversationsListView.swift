// Pr0gramm/Pr0gramm/Features/Views/Inbox/ConversationsListView.swift

import SwiftUI

/// The conversations in the "Privat" tab of the inbox.
struct ConversationsListView: View {
    let conversations: [InboxConversation]
    let isLoading: Bool
    @Binding var errorMessage: String?

    let onRefresh: () async -> Void
    let onSelectConversation: (String) -> Void

    @State private var searchText = ""
    /// Short lists are easier to scan than to search.
    private static let minCountForSearch = 8

    private var visibleConversations: [InboxConversation] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return conversations }
        return conversations.filter { $0.name.localizedStandardContains(query) }
    }

    var body: some View {
        List {
            if conversations.count >= Self.minCountForSearch {
                searchField
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            }

            if let errorMessage, !conversations.isEmpty {
                InboxErrorBanner(message: errorMessage) { self.errorMessage = nil }
                    .listRowSeparator(.hidden)
            }

            ForEach(visibleConversations) { conversation in
                Button {
                    onSelectConversation(conversation.name)
                } label: {
                    InboxConversationRow(conversation: conversation)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 9, leading: 16, bottom: 9, trailing: 16))
                .listRowSeparator(.hidden)
            }

            if visibleConversations.isEmpty, !conversations.isEmpty {
                ContentUnavailableView(
                    "Keine Unterhaltung gefunden",
                    systemImage: "magnifyingglass",
                    description: Text("Über den Stift oben rechts kannst du jemandem neu schreiben.")
                )
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .refreshable { await onRefresh() }
        .overlay {
            if conversations.isEmpty {
                placeholder
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Nutzer suchen", text: $searchText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !searchText.isEmpty {
                Button("Suche leeren", systemImage: "xmark.circle.fill") { searchText = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemFill), in: .capsule)
    }

    @ViewBuilder
    private var placeholder: some View {
        if let errorMessage {
            ContentUnavailableView {
                Label("Das hat nicht geklappt", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Erneut versuchen") { Task { await onRefresh() } }
            }
        } else if isLoading {
            ProgressView("Lade Unterhaltungen …")
        } else {
            ContentUnavailableView(
                InboxViewMessageType.privateMessages.emptyTitle,
                systemImage: InboxViewMessageType.privateMessages.systemImage,
                description: Text(InboxViewMessageType.privateMessages.emptyDescription)
            )
        }
    }
}
