// Pr0gramm/Pr0gramm/Shared/CommentNavigator.swift

import SwiftUI

/// Finds comments by their text or author.
enum CommentSearch {
    /// Returns the matching comment IDs in display order.
    static func matches(for query: String, in comments: [FlatCommentDisplayItem]) -> [Int] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return comments
            .filter {
                $0.comment.content.localizedStandardContains(query)
                    || $0.comment.name?.localizedStandardContains(query) == true
            }
            .map(\.id)
    }
}

/// Drives jumping between main comments and searching inside the comments of one post.
@Observable
@MainActor
final class CommentNavigator {
    private(set) var comments: [FlatCommentDisplayItem] = []
    private var topLevelIDs: [Int] = []

    /// The last main comment whose top edge has reached the top of the screen.
    private(set) var lastPassedTopLevelID: Int?
    /// The jump and search buttons appear only while comments are on screen.
    var areCommentsOnScreen = false

    var isSearching = false {
        didSet {
            guard !isSearching else { return }
            query = ""
        }
    }
    var query = "" {
        didSet { if oldValue != query { updateMatches(keepingCurrent: false) } }
    }
    private(set) var matches: [Int] = []
    private(set) var currentMatchID: Int?

    var currentMatchNumber: Int? {
        currentMatchID.flatMap { matches.firstIndex(of: $0) }.map { $0 + 1 }
    }

    func setComments(_ newComments: [FlatCommentDisplayItem]) {
        comments = newComments
        topLevelIDs = newComments.filter { $0.level == 0 }.map(\.id)
        if let lastPassedTopLevelID, !topLevelIDs.contains(lastPassedTopLevelID) {
            self.lastPassedTopLevelID = nil
        }
        if isSearching {
            updateMatches(keepingCurrent: true)
        }
    }

    // MARK: - Main comments

    /// The main comment to jump to next. Nil at the last one.
    var nextTopLevelID: Int? {
        guard let lastPassedTopLevelID, let index = topLevelIDs.firstIndex(of: lastPassedTopLevelID) else {
            return topLevelIDs.first
        }
        return index + 1 < topLevelIDs.count ? topLevelIDs[index + 1] : nil
    }

    /// Rows report this while they scroll. Lazy rows stop reporting once they leave the screen,
    /// so every report also settles the state of the rows before or after it.
    func topLevelComment(_ id: Int, hasReachedTop: Bool) {
        guard let index = topLevelIDs.firstIndex(of: id) else { return }
        let lastPassedIndex = lastPassedTopLevelID.flatMap { topLevelIDs.firstIndex(of: $0) } ?? -1
        if hasReachedTop, index > lastPassedIndex {
            lastPassedTopLevelID = id
        } else if !hasReachedTop, index <= lastPassedIndex {
            lastPassedTopLevelID = index > 0 ? topLevelIDs[index - 1] : nil
        }
    }

    // MARK: - Search

    func selectNextMatch() { moveMatch(by: 1) }
    func selectPreviousMatch() { moveMatch(by: -1) }

    private func moveMatch(by offset: Int) {
        guard !matches.isEmpty else { return }
        let index = currentMatchID.flatMap { matches.firstIndex(of: $0) } ?? 0
        currentMatchID = matches[(index + offset + matches.count) % matches.count]
    }

    private func updateMatches(keepingCurrent: Bool) {
        matches = CommentSearch.matches(for: query, in: comments)
        if !keepingCurrent || currentMatchID.map({ !matches.contains($0) }) ?? true {
            currentMatchID = matches.first
        }
    }
}

/// Floating buttons over the comments. The search turns them into a search bar.
struct CommentToolsOverlay: View {
    @Bindable var navigator: CommentNavigator
    let totalCommentCount: Int
    /// Space covered by the tab bar. Not needed while the keyboard covers the tab bar.
    var bottomObstruction: CGFloat = 0
    let scrollTo: (Int) -> Void

    @FocusState private var isSearchFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if navigator.isSearching {
                searchBar
            } else if navigator.areCommentsOnScreen, navigator.comments.count > 1 {
                buttons
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8 + (isSearchFieldFocused ? 0 : bottomObstruction))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: navigator.isSearching)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: navigator.areCommentsOnScreen)
        .onChange(of: navigator.currentMatchID) { _, id in
            if let id { scrollTo(id) }
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            circleButton("In Kommentaren suchen", systemImage: "magnifyingglass") {
                navigator.isSearching = true
                isSearchFieldFocused = true
            }
            circleButton("Zum nächsten Hauptkommentar", systemImage: "chevron.down") {
                if let id = navigator.nextTopLevelID { scrollTo(id) }
            }
            .disabled(navigator.nextTopLevelID == nil)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .transition(.opacity)
    }

    private func circleButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 46, height: 46)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(CommentToolBackground(shape: .circle))
        .accessibilityLabel(title)
    }

    private var searchBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Text oder Nutzer", text: $navigator.query)
                    .focused($isSearchFieldFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { navigator.selectNextMatch() }
                    .onAppear { isSearchFieldFocused = true }

                if !navigator.query.isEmpty {
                    Text("\(navigator.currentMatchNumber ?? 0)/\(navigator.matches.count)")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityLabel("Treffer \(navigator.currentMatchNumber ?? 0) von \(navigator.matches.count)")
                }
                Button("Vorheriger Treffer", systemImage: "chevron.up", action: navigator.selectPreviousMatch)
                    .disabled(navigator.matches.isEmpty)
                Button("Nächster Treffer", systemImage: "chevron.down", action: navigator.selectNextMatch)
                    .disabled(navigator.matches.isEmpty)
                Button("Suche schließen", systemImage: "xmark") { navigator.isSearching = false }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)

            if navigator.comments.count < totalCommentCount {
                Text("Eingeklappte Antworten werden nicht durchsucht.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .modifier(CommentToolBackground(shape: .rect(cornerRadius: 24)))
        .transition(.opacity)
    }
}

private struct CommentToolBackground<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
    }
}
