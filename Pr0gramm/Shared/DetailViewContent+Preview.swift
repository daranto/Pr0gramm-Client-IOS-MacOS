// Pr0gramm/Pr0gramm/Shared/DetailViewContent+Preview.swift

import SwiftUI

// --- Preview Code ---
@MainActor
struct PreviewWrapper: View {
    @State var previewLinkTarget: PreviewLinkTarget? = nil
    @State var userProfileSheetTarget: UserProfileSheetTarget? = nil
    @State var fullscreenTarget: FullscreenImageTarget? = nil
    @State var collapsedIDs: Set<Int> = []
    @State var settings = AppSettings()
    @State var authService: AuthService
    @State var navService = NavigationService()
    @State var playerManager = VideoPlayerManager()
    @State private var commentReplyTarget: ReplyTarget? = nil
    @State private var collectionSelectionSheetTarget: CollectionSelectionSheetTarget? = nil
    @State private var previewTargetCommentID: Int? = 2

    let sampleItem: Item

    init(isLoggedIn: Bool = true) {
        let tempSettings = AppSettings()
        _settings = State(wrappedValue: tempSettings)
        let tempAuthService = AuthService(appSettings: tempSettings)

        tempAuthService.isLoggedIn = isLoggedIn
        if isLoggedIn {
            let collections = [
                ApiCollection(id: 1, name: "Standard", keyword: "standard", isPublic: 0, isDefault: 1, itemCount: 10),
                ApiCollection(id: 2, name: "Lustig", keyword: "lustig", isPublic: 0, isDefault: 0, itemCount: 5)
            ]
            tempAuthService.currentUser = UserInfo(id: 99, name: "PreviewUser", registered: 1, score: 100, mark: 1, badges: nil, collections: collections)
            #if DEBUG
            tempAuthService.setUserCollectionsForPreview(collections)
            #endif
            tempAuthService.userNonce = "preview_nonce"
            tempAuthService.favoritedItemIDs = [2]
            tempAuthService.votedItemStates = [1: 1]
            tempAuthService.votedTagStates = [1:1, 3:-1]
            tempSettings.selectedCollectionIdForFavorites = 1
        }
         _authService = State(wrappedValue: tempAuthService)
         self.sampleItem = Item(id: 2, promoted: 1002, userId: 1, down: 9, up: 203, created: Int(Date().timeIntervalSince1970) - 100, image: "vid1.mp4", thumb: "t2.jpg", fullsize: nil, preview: nil, width: 1920, height: 1080, audio: true, source: nil, flags: 1, user: "UserA", mark: 1, repost: false, variants: nil, subtitles: nil, favorited: isLoggedIn ? true : false)
    }

    func toggleCollapse(_ id: Int) { if collapsedIDs.contains(id) { collapsedIDs.remove(id) } else { collapsedIDs.insert(id) } }
    func isCollapsed(_ id: Int) -> Bool { collapsedIDs.contains(id) }

    var body: some View {
        let previewHandler = KeyboardActionHandler()
        let previewTags: [ItemTag] = [ ItemTag(id: 1, confidence: 0.9, tag: "TopTag1"), ItemTag(id: 2, confidence: 0.8, tag: "TopTag2"), ItemTag(id: 3, confidence: 0.7, tag: "TopTag3"), ItemTag(id: 4, confidence: 0.6, tag: "beim lesen programmieren gelernt") ]
        let sampleComments = [ ItemComment(id: 1, parent: 0, content: "Kommentar 1 http://pr0gramm.com/new/54321", created: Int(Date().timeIntervalSince1970)-100, up: 5, down: 0, confidence: 0.9, name: "User", mark: 1, itemId: 2), ItemComment(id: 2, parent: 1, content: "Antwort 1.1", created: Int(Date().timeIntervalSince1970)-50, up: 2, down: 0, confidence: 0.8, name: "User2", mark: 2, itemId: 2) ]
        let previewFlatComments = flattenHierarchyForPreview(comments: sampleComments)

        NavigationStack {
            DetailViewContent(
                item: sampleItem,
                keyboardActionHandler: previewHandler,
                playerManager: playerManager,
                currentSubtitleText: "Dies ist ein Test-Untertitel",
                onWillBeginFullScreen: {}, onWillEndFullScreen: {},
                displayedTags: Array(previewTags.prefix(4)),
                totalTagCount: previewTags.count,
                showingAllTags: false,
                flatComments: previewFlatComments,
                totalCommentCount: previewFlatComments.count,
                infoLoadingStatus: .loaded,
                previewLinkTarget: $previewLinkTarget,
                userProfileSheetTarget: $userProfileSheetTarget,
                fullscreenImageTarget: $fullscreenTarget,
                isFavorited: authService.favoritedItemIDs.contains(sampleItem.id),
                toggleFavoriteAction: { Task { print("Preview Toggle Fav (Standard Collection)") } },
                showCollectionSelectionAction: {
                    print("Preview: Show Collection Selection Tapped")
                    self.collectionSelectionSheetTarget = CollectionSelectionSheetTarget(item: sampleItem)
                },
                showAllTagsAction: {},
                isCommentCollapsed: isCollapsed,
                toggleCollapseAction: toggleCollapse,
                currentVote: authService.votedItemStates[sampleItem.id] ?? 0,
                upvoteAction: { print("Preview Upvote Tapped") },
                downvoteAction: { print("Preview Downvote Tapped") },
                showCommentInputAction: { itemId, parentId in
                     print("Preview Show Comment Input Tapped for itemId: \(itemId), parentId: \(parentId)")
                     self.commentReplyTarget = ReplyTarget(itemId: itemId, parentId: parentId)
                },
                targetCommentID: previewTargetCommentID,
                onHighlightCompletedForCommentID: { completedID in
                    print("Preview: Highlight completed for comment \(completedID), clearing previewTargetCommentID.")
                    if previewTargetCommentID == completedID {
                        previewTargetCommentID = nil
                    }
                },
                upvoteTagAction: { tagId in print("Preview: Upvote Tag \(tagId)") },
                downvoteTagAction: { tagId in print("Preview: Downvote Tag \(tagId)") },
                addTagsAction: { tagsToAdd in
                    print("Preview: Add tags action called with: \(tagsToAdd)")
                    try? await Task.sleep(for: .seconds(1))
                    return nil
                },
                upvoteCommentAction: { commentId in print("Preview: Upvote comment \(commentId)") },
                downvoteCommentAction: { commentId in print("Preview: Downvote comment \(commentId)") },
                cycleSubtitleModeAction: {
                    print("Preview: Cycle subtitle mode tapped.")
                    settings.cycleSubtitleMode()
                },
                onTagTappedInSheetCallback: nil
            )
            .sheet(item: $commentReplyTarget) { target in CommentInputView(itemId: target.itemId, parentId: target.parentId, onSubmit: { _ in }) }
            .sheet(item: $userProfileSheetTarget) { target in Text("Preview: User Profile Sheet for \(target.username)") }
            .sheet(item: $fullscreenTarget) { target in FullscreenImageView(item: target.item) }
            .sheet(item: $collectionSelectionSheetTarget) { target in
                CollectionSelectionView(item: target.item) { selectedCollection in
                     print("Preview: Collection '\(selectedCollection.name)' selected.")
                }
                .environment(authService)
                .environment(settings)
            }
            .environment(navService)
            .environment(settings)
            .environment(authService)
            .environment(\.horizontalSizeClass, .compact)
            .preferredColorScheme(.dark)
            .task { playerManager.configure(settings: settings) }
        }
    }
}

@MainActor func flattenHierarchyForPreview(comments: [ItemComment], maxDepth: Int = .max) -> [FlatCommentDisplayItem] {
    var flatList: [FlatCommentDisplayItem] = []
    let childrenByParentId = Dictionary(grouping: comments.filter { $0.parent != nil && $0.parent != 0 }, by: { $0.parent! })
    let commentDict = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
    func traverse(commentId: Int, currentLevel: Int) {
        guard currentLevel <= maxDepth, let comment = commentDict[commentId] else { return }
        let children = childrenByParentId[commentId] ?? []
        let hasChildren = !children.isEmpty
        flatList.append(FlatCommentDisplayItem(id: comment.id, comment: comment, level: currentLevel, hasChildren: hasChildren))
        guard currentLevel < maxDepth else { return }
        children.forEach { traverse(commentId: $0.id, currentLevel: currentLevel + 1) }
    }
    let topLevelComments = comments.filter { $0.parent == nil || $0.parent == 0 }
    topLevelComments.forEach { traverse(commentId: $0.id, currentLevel: 0) }
    return flatList
}

#Preview("Compact - Limited Tags (Logged In)") {
    PreviewWrapper(isLoggedIn: true)
}

#Preview("Compact - Limited Tags (Logged Out)") {
     PreviewWrapper(isLoggedIn: false)
}

// MARK: - Video Player mit Mute Button (für Mac)
