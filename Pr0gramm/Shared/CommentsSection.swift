// Pr0gramm/Pr0gramm/Shared/CommentsSection.swift
// --- START OF COMPLETE FILE ---

import SwiftUI

struct CommentsSection: View {
    let flatComments: [FlatCommentDisplayItem]
    let totalCommentCount: Int
    let status: InfoLoadingStatus
    let uploaderName: String
    @Binding var previewLinkTarget: PreviewLinkTarget?
    @Binding var userProfileSheetTarget: UserProfileSheetTarget?
    let isCommentCollapsed: (Int) -> Bool
    let toggleCollapseAction: (Int) -> Void
    let showCommentInputAction: (Int) -> Void // parentId
    let targetCommentID: Int?
    let onHighlightCompletedForCommentID: (Int) -> Void
    let onUpvoteComment: (Int) -> Void
    let onDownvoteComment: (Int) -> Void
    var navigator: CommentNavigator? = nil

    // --- MODIFICATION START: Ein Strich pro Ebene in Akzentfarbe ---
    /// Pro Kommentar genau eine vertikale Linie in der App-Akzentfarbe.
    /// Die Einrückung richtet sich nach der Ebene (level), Top-Level hat ebenfalls eine Linie.
    private static let threadLineWidth: CGFloat = 2
    private static let threadLineSpacing: CGFloat = 6
    private static func indentWidth(for level: Int) -> CGFloat {
        // Abstand setzt sich aus (level * (Spacing + Linienbreite)) zusammen
        return CGFloat(level) * (threadLineSpacing + threadLineWidth)
    }
    // --- MODIFICATION END ---
    
    private var commentsToDisplay: [FlatCommentDisplayItem] {
        return flatComments
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().padding(.bottom, 5)
            commentContent
        }
    }

    @ViewBuilder
    private var commentContent: some View {
        switch status {
        case .idle, .loading:
             ProgressView("Lade Kommentare...")
                 .frame(maxWidth: .infinity, alignment: .center).padding()
        case .error(let message):
             VStack {
                 Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange).font(.title)
                 Text("Fehler beim Laden der Kommentare").foregroundColor(.red).padding(.top, 2)
                 Text(message).font(.caption).foregroundColor(.secondary).padding(.horizontal)
             }
             .frame(maxWidth: .infinity, alignment: .center).padding()
             .onAppear { print("CommentsSection Error Detail: \(message)") }
        case .loaded:
             if flatComments.isEmpty && totalCommentCount > 0 {
                  Text("Alle Kommentare sind eingeklappt oder entsprechen nicht den Filtern.")
                       .foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center).padding()
             } else if totalCommentCount == 0 {
                  Text("Keine Kommentare vorhanden.")
                       .foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .center).padding()
             } else {
                 LazyVStack(alignment: .leading, spacing: 0) {
                     ForEach(commentsToDisplay) { flatItem in
                        HStack(alignment: .top, spacing: 0) {
                            // Container für die vertikalen Linien
                            HStack(spacing: 0) {
                                // Einrückung entsprechend der Ebene
                                Color.clear
                                    .frame(width: Self.indentWidth(for: flatItem.level))
                                // Genau eine vertikale Linie in Akzentfarbe
                                Rectangle()
                                    .fill(Color.accentColor)
                                    .frame(width: Self.threadLineWidth)
                                    .clipShape(Capsule())
                            }
                            .padding(.trailing, 6) // Abstand zwischen Linie und Kommentar
                            
                            // Container für den Kommentar selbst und den Divider darunter
                            VStack(alignment: .leading, spacing: 0) {
                                CommentView(
                                    comment: flatItem.comment,
                                    uploaderName: uploaderName,
                                    previewLinkTarget: $previewLinkTarget,
                                    userProfileSheetTarget: $userProfileSheetTarget,
                                    hasChildren: flatItem.hasChildren,
                                    isCollapsed: isCommentCollapsed(flatItem.id),
                                    onToggleCollapse: { toggleCollapseAction(flatItem.id) },
                                    onReply: { showCommentInputAction(flatItem.id) },
                                    targetCommentID: targetCommentID,
                                    onHighlightCompleted: onHighlightCompletedForCommentID,
                                    onUpvoteComment: { onUpvoteComment(flatItem.id) },
                                    onDownvoteComment: { onDownvoteComment(flatItem.id) }
                                )

                                if !isCommentCollapsed(flatItem.id) {
                                     Divider().padding(.top, 4)
                                }
                            }
                        }
                        .padding(.trailing, 8)
                        .padding(.bottom, 4)
                        .background(navigator?.currentMatchID == flatItem.id ? Color.accentColor.opacity(0.18) : .clear)
                        .modifier(TopLevelCommentTracking(item: flatItem, navigator: navigator))
                        .id(flatItem.id)
                     }
                 }
                 .padding(.vertical, 5)
                 .onGeometryChange(for: Bool.self) { proxy in
                     guard let viewport = proxy.bounds(of: .scrollView(axis: .vertical)) else { return false }
                     return viewport.maxY > 120 && viewport.minY < proxy.size.height
                 } action: { navigator?.areCommentsOnScreen = $0 }
             }
        }
    }
}

/// Reports when a main comment scrolls past the top edge.
private struct TopLevelCommentTracking: ViewModifier {
    let item: FlatCommentDisplayItem
    let navigator: CommentNavigator?

    func body(content: Content) -> some View {
        if let navigator, item.level == 0 {
            content.onGeometryChange(for: Bool.self) { proxy in
                // `bounds` is the visible area in this row's coordinates.
                guard let viewport = proxy.bounds(of: .scrollView(axis: .vertical)) else { return false }
                return viewport.minY > -4
            } action: { hasReachedTop in
                navigator.topLevelComment(item.id, hasReachedTop: hasReachedTop)
            }
        } else {
            content
        }
    }
}

// Previews (bleiben unverändert)
@MainActor private func createPreviewFlatCommentsHelper(maxDepth: Int = 5) -> [FlatCommentDisplayItem] {
    let comment1 = ItemComment(id: 1, parent: 0, content: "Top 1", created: 1, up: 10, down: 0, confidence: 1, name: "UserA", mark: 1)
    let comment2 = ItemComment(id: 2, parent: 1, content: "Reply 1.1", created: 2, up: 5, down: 0, confidence: 1, name: "UserB", mark: 2)
    let comment3 = ItemComment(id: 3, parent: 1, content: "Reply 1.2", created: 3, up: 2, down: 0, confidence: 1, name: "UserC", mark: 1)
    let comment4 = ItemComment(id: 4, parent: 2, content: "Reply 1.1.1", created: 4, up: 1, down: 0, confidence: 1, name: "UserD", mark: 0)
    let comment5 = ItemComment(id: 5, parent: 0, content: "Top 2", created: 5, up: 8, down: 1, confidence: 1, name: "UserA", mark: 1)
    return [
        FlatCommentDisplayItem(id: 1, comment: comment1, level: 0, hasChildren: true),
        FlatCommentDisplayItem(id: 2, comment: comment2, level: 1, hasChildren: true),
        FlatCommentDisplayItem(id: 4, comment: comment4, level: 2, hasChildren: false),
        FlatCommentDisplayItem(id: 3, comment: comment3, level: 1, hasChildren: false),
        FlatCommentDisplayItem(id: 5, comment: comment5, level: 0, hasChildren: false)
    ]
}

private struct CommentsSectionPreviewWrapper<Content: View>: View {
    @State private var previewTargetLink: PreviewLinkTarget? = nil
    @State private var userProfileTargetLink: UserProfileSheetTarget? = nil
    @State private var collapsedIDs: Set<Int> = []
    let initialTargetCommentIDForPreview: Int?

    let content: (Binding<PreviewLinkTarget?>, Binding<UserProfileSheetTarget?>, @escaping (Int) -> Bool, @escaping (Int) -> Void, @escaping (Int) -> Void, Int?, @escaping (Int) -> Void, @escaping (Int) -> Void, @escaping (Int) -> Void) -> Content

    init(previewTargetCommentID: Int? = nil, @ViewBuilder content: @escaping (Binding<PreviewLinkTarget?>, Binding<UserProfileSheetTarget?>, @escaping (Int) -> Bool, @escaping (Int) -> Void, @escaping (Int) -> Void, Int?, @escaping (Int) -> Void, @escaping (Int) -> Void, @escaping (Int) -> Void) -> Content) {
        self.initialTargetCommentIDForPreview = previewTargetCommentID
        self.content = content
    }

    private func isCollapsed(_ id: Int) -> Bool { collapsedIDs.contains(id) }
    private func toggleCollapse(_ id: Int) { if collapsedIDs.contains(id) { collapsedIDs.remove(id) } else { collapsedIDs.insert(id) } }
    private func showCommentInput(_ parentId: Int) { print("Preview: Show Comment Input for parentId: \(parentId)") }
    private func highlightCompletedLog(_ id: Int) { print("Preview: Highlight completed for comment ID \(id)")}
    private func upvoteCommentLog(_ id: Int) { print("Preview: Upvote comment ID \(id)")}
    private func downvoteCommentLog(_ id: Int) { print("Preview: Downvote comment ID \(id)")}

    var body: some View {
        content($previewTargetLink, $userProfileTargetLink, isCollapsed, toggleCollapse, showCommentInput, initialTargetCommentIDForPreview, highlightCompletedLog, upvoteCommentLog, downvoteCommentLog)
            .environment(AppSettings())
            .environment(AuthService(appSettings: AppSettings()))
    }
}


#Preview("Loaded All Comments") {
    CommentsSectionPreviewWrapper(previewTargetCommentID: 2) { $linkTarget, $userTarget, isCollapsed, toggleCollapse, showCommentInput, actualTargetCommentIDInContent, highlightCompletedCb, upvoteCommentCb, downvoteCommentCb in
        ScrollView {
             let comments = createPreviewFlatCommentsHelper()
             let previewUploader = "UserA"
            CommentsSection(
                flatComments: comments,
                totalCommentCount: comments.count,
                status: .loaded,
                uploaderName: previewUploader,
                previewLinkTarget: $linkTarget,
                userProfileSheetTarget: $userTarget,
                isCommentCollapsed: isCollapsed,
                toggleCollapseAction: toggleCollapse,
                showCommentInputAction: showCommentInput,
                targetCommentID: actualTargetCommentIDInContent,
                onHighlightCompletedForCommentID: highlightCompletedCb,
                onUpvoteComment: upvoteCommentCb,
                onDownvoteComment: downvoteCommentCb
            )
        }
    }
}

#Preview("Loading") { CommentsSectionPreviewWrapper { $linkTarget, $userTarget, isCollapsed, toggleCollapse, showCommentInput, actualTargetCommentIDInContent, highlightCompletedCb, upvoteCommentCb, downvoteCommentCb in CommentsSection(flatComments: [], totalCommentCount: 0, status: .loading, uploaderName: "Test", previewLinkTarget: $linkTarget, userProfileSheetTarget: $userTarget, isCommentCollapsed: isCollapsed, toggleCollapseAction: toggleCollapse, showCommentInputAction: showCommentInput, targetCommentID: actualTargetCommentIDInContent, onHighlightCompletedForCommentID: highlightCompletedCb, onUpvoteComment: upvoteCommentCb, onDownvoteComment: downvoteCommentCb) } }
#Preview("Error") { CommentsSectionPreviewWrapper { $linkTarget, $userTarget, isCollapsed, toggleCollapse, showCommentInput, actualTargetCommentIDInContent, highlightCompletedCb, upvoteCommentCb, downvoteCommentCb in CommentsSection(flatComments: [], totalCommentCount: 0, status: .error("Netzwerkfehler."), uploaderName: "Test", previewLinkTarget: $linkTarget, userProfileSheetTarget: $userTarget, isCommentCollapsed: isCollapsed, toggleCollapseAction: toggleCollapse, showCommentInputAction: showCommentInput, targetCommentID: actualTargetCommentIDInContent, onHighlightCompletedForCommentID: highlightCompletedCb, onUpvoteComment: upvoteCommentCb, onDownvoteComment: downvoteCommentCb) } }
#Preview("Empty") { CommentsSectionPreviewWrapper { $linkTarget, $userTarget, isCollapsed, toggleCollapse, showCommentInput, actualTargetCommentIDInContent, highlightCompletedCb, upvoteCommentCb, downvoteCommentCb in CommentsSection(flatComments: [], totalCommentCount: 0, status: .loaded, uploaderName: "Test", previewLinkTarget: $linkTarget, userProfileSheetTarget: $userTarget, isCommentCollapsed: isCollapsed, toggleCollapseAction: toggleCollapse, showCommentInputAction: showCommentInput, targetCommentID: actualTargetCommentIDInContent, onHighlightCompletedForCommentID: highlightCompletedCb, onUpvoteComment: upvoteCommentCb, onDownvoteComment: downvoteCommentCb) } }

// --- END OF COMPLETE FILE ---


