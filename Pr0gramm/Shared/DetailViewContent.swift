// Pr0gramm/Pr0gramm/Shared/DetailViewContent.swift
// --- START OF COMPLETE FILE ---

import SwiftUI
import AVKit
import Combine
import os
import Kingfisher
import UIKit // Für UIPasteboard und UIImage

// InfoLoadingStatus enum
enum InfoLoadingStatus: Equatable { case idle; case loading; case loaded; case error(String) }

struct SheetTagSearchTarget: Identifiable, Equatable {
    let value: String
    var id: String { value }
}

/// The main content area for the item detail view, arranging media, info, tags, and comments.
@MainActor
struct DetailViewContent: View {
    let item: Item
    @ObservedObject var keyboardActionHandler: KeyboardActionHandler
    @Bindable var playerManager: VideoPlayerManager
    let currentSubtitleText: String?
    let onWillBeginFullScreen: () -> Void
    let onWillEndFullScreen: () -> Void

    let displayedTags: [ItemTag]
    let totalTagCount: Int
    let showingAllTags: Bool

    let flatComments: [FlatCommentDisplayItem]
    let totalCommentCount: Int

    let infoLoadingStatus: InfoLoadingStatus
    @Binding var previewLinkTarget: PreviewLinkTarget?
    @Binding var userProfileSheetTarget: UserProfileSheetTarget?
    @Binding var fullscreenImageTarget: FullscreenImageTarget?
    let isFavorited: Bool
    let toggleFavoriteAction: () async -> Void
    let showCollectionSelectionAction: () -> Void
    let showAllTagsAction: () -> Void

    let isCommentCollapsed: (Int) -> Bool
    let toggleCollapseAction: (Int) -> Void

    let currentVote: Int
    let upvoteAction: () -> Void
    let downvoteAction: () -> Void
    let showCommentInputAction: (Int, Int) -> Void

    let targetCommentID: Int?
    let onHighlightCompletedForCommentID: (Int) -> Void
    
    let upvoteTagAction: (Int) -> Void
    let downvoteTagAction: (Int) -> Void
    let addTagsAction: (String) async -> String?
    let upvoteCommentAction: (Int) -> Void
    let downvoteCommentAction: (Int) -> Void
    let cycleSubtitleModeAction: () -> Void
    
    let onTagTappedInSheetCallback: ((String) -> Void)?

    @Environment(NavigationService.self) var navigationService
    @Environment(AuthService.self) var authService
    @Environment(AppSettings.self) var settings
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var viewportSize: CGSize = .zero
    @State private var commentNavigator = CommentNavigator()
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "DetailViewContent")
    @State var isProcessingFavorite = false
    @State var showingShareOptions = false
    @State var itemToShare: ShareableItemWrapper? = nil
    @State var isPreparingShare = false
    @State var sharePreparationError: String? = nil
    @State private var didAttemptScrollToTarget = false
    
    @State var showingAddTagSheet = false
    @State var newTagText = ""
    @State var addTagError: String? = nil
    @State var isAddingTags: Bool = false

    @State var tagForSheetSearch: SheetTagSearchTarget? = nil
    @State private var wasPlayingBeforeAnySheet: Bool = false
    
    // Feedback States
    @State var copyFeedbackMessage: String? = nil

    init(
        item: Item,
        keyboardActionHandler: KeyboardActionHandler,
        playerManager: VideoPlayerManager,
        currentSubtitleText: String?,
        onWillBeginFullScreen: @escaping () -> Void,
        onWillEndFullScreen: @escaping () -> Void,
        displayedTags: [ItemTag],
        totalTagCount: Int,
        showingAllTags: Bool,
        flatComments: [FlatCommentDisplayItem],
        totalCommentCount: Int,
        infoLoadingStatus: InfoLoadingStatus,
        previewLinkTarget: Binding<PreviewLinkTarget?>,
        userProfileSheetTarget: Binding<UserProfileSheetTarget?>,
        fullscreenImageTarget: Binding<FullscreenImageTarget?>,
        isFavorited: Bool,
        toggleFavoriteAction: @escaping () async -> Void,
        showCollectionSelectionAction: @escaping () -> Void,
        showAllTagsAction: @escaping () -> Void,
        isCommentCollapsed: @escaping (Int) -> Bool,
        toggleCollapseAction: @escaping (Int) -> Void,
        currentVote: Int,
        upvoteAction: @escaping () -> Void,
        downvoteAction: @escaping () -> Void,
        showCommentInputAction: @escaping (Int, Int) -> Void,
        targetCommentID: Int?,
        onHighlightCompletedForCommentID: @escaping (Int) -> Void,
        upvoteTagAction: @escaping (Int) -> Void,
        downvoteTagAction: @escaping (Int) -> Void,
        addTagsAction: @escaping (String) async -> String?,
        upvoteCommentAction: @escaping (Int) -> Void,
        downvoteCommentAction: @escaping (Int) -> Void,
        cycleSubtitleModeAction: @escaping () -> Void,
        onTagTappedInSheetCallback: ((String) -> Void)? = nil
    ) {
        self.item = item
        self.keyboardActionHandler = keyboardActionHandler
        self.playerManager = playerManager
        self.currentSubtitleText = currentSubtitleText
        self.onWillBeginFullScreen = onWillBeginFullScreen
        self.onWillEndFullScreen = onWillEndFullScreen
        self.displayedTags = displayedTags
        self.totalTagCount = totalTagCount
        self.showingAllTags = showingAllTags
        self.flatComments = flatComments
        self.totalCommentCount = totalCommentCount
        self.infoLoadingStatus = infoLoadingStatus
        self._previewLinkTarget = previewLinkTarget
        self._userProfileSheetTarget = userProfileSheetTarget
        self._fullscreenImageTarget = fullscreenImageTarget
        self.isFavorited = isFavorited
        self.toggleFavoriteAction = toggleFavoriteAction
        self.showCollectionSelectionAction = showCollectionSelectionAction
        self.showAllTagsAction = showAllTagsAction
        self.isCommentCollapsed = isCommentCollapsed
        self.toggleCollapseAction = toggleCollapseAction
        self.currentVote = currentVote
        self.upvoteAction = upvoteAction
        self.downvoteAction = downvoteAction
        self.showCommentInputAction = showCommentInputAction
        self.targetCommentID = targetCommentID
        self.onHighlightCompletedForCommentID = onHighlightCompletedForCommentID
        self.upvoteTagAction = upvoteTagAction
        self.downvoteTagAction = downvoteTagAction
        self.addTagsAction = addTagsAction
        self.upvoteCommentAction = upvoteCommentAction
        self.downvoteCommentAction = downvoteCommentAction
        self.cycleSubtitleModeAction = cycleSubtitleModeAction
        self.onTagTappedInSheetCallback = onTagTappedInSheetCallback
    }

    @ViewBuilder private var mediaContentInternal: some View {
        ZStack(alignment: .bottom) {
            Group {
                if item.isVideo {
                    if playerManager.showRetryButton && playerManager.playerItemID == item.id {
                        VStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.largeTitle)
                                .foregroundColor(.orange)
                            Text(playerManager.playerError ?? "Video konnte nicht geladen werden")
                                .foregroundColor(.white)
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Button("Erneut versuchen") {
                                playerManager.forceRetry()
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                    } else if let actualPlayer = playerManager.player, playerManager.playerItemID == item.id {
                        VideoPlayerWithMuteButton(
                            player: actualPlayer,
                            handler: keyboardActionHandler,
                            onWillBeginFullScreen: onWillBeginFullScreen,
                            onWillEndFullScreen: onWillEndFullScreen,
                            horizontalSizeClass: horizontalSizeClass,
                            itemID: item.id
                        )
                    } else if playerManager.itemWaitingForManualStart?.id == item.id {
                        ManualVideoStartView(item: item) { playerManager.startWaitingVideo() }
                    } else {
                        Rectangle().fill(.black).overlay(ProgressView().tint(.white))
                    }
                } else {
                    DetailImageView(item: item, horizontalSizeClass: horizontalSizeClass, fullscreenImageTarget: $fullscreenImageTarget)
                }
            }

            if let subtitle = currentSubtitleText, !subtitle.isEmpty {
                 Text(subtitle)
                     .font(UIConstants.footnoteFont.weight(.medium))
                     .foregroundColor(.white)
                     .padding(.horizontal, 8)
                     .padding(.vertical, 4)
                     .background(.black.opacity(0.65))
                     .clipShape(.rect(cornerRadius: 4))
                     .multilineTextAlignment(.center)
                     .padding(.bottom, horizontalSizeClass == .compact ? 40 : 20)
                     .padding(.horizontal)
                     .transition(.opacity.animation(.easeInOut(duration: 0.2)))
                     .id("subtitle_\(subtitle)")
            }
        }
    }

    @ViewBuilder
    private var commentsWrapper: some View {
        if horizontalSizeClass == .regular && !settings.forcePhoneLayoutOnPadAndMac && !fillsViewportWithVideo {
            regularLayout
        } else {
            compactLayout
        }
    }
    
    @ViewBuilder
    private var regularLayout: some View {
         HStack(alignment: .top, spacing: 0) {
            mediaContentInternal
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            VStack(spacing: 0) {
                infoAndTagsContent
                    .padding(.horizontal)
                    .padding(.top, 10)
                    .padding(.bottom, 8)

                if authService.isLoggedIn {
                    commentsContentSectionWithScrollReader(proxyEnabled: true)
                        .padding([.horizontal, .bottom])
                } else {
                    loginHintView()
                        .padding(.horizontal)
                        .padding(.bottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .safeAreaInset(edge: .bottom) {
            // Create invisible spacer that matches tab bar height (for iPad with tab bar)
            Color.clear
                .frame(height: 32 + 40 + (UIApplication.shared.safeAreaInsets.bottom > 0 ? 4 : 8))
        }
    }
    
    @ViewBuilder
    private var compactLayout: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    GeometryReader { geo in
                        mediaContentInternal
                            .frame(width: geo.size.width, height: geo.size.width / mediaAspectRatio)
                    }
                    .aspectRatio(mediaAspectRatio, contentMode: .fit)
                    // Extends into the safe area, so that no bright strip shows beside the notch.
                    .background(fillsViewportWithVideo ? Color.black : Color.clear)
                    infoAndTagsContent.padding(.horizontal).padding(.vertical, 10)
                    if authService.isLoggedIn {
                        commentsContentSection(scrollViewProxy: proxy)
                            .padding(.horizontal).padding(.bottom, 10)
                    } else {
                        loginHintView()
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    // Create invisible spacer that matches tab bar height
                    Color.clear
                        .frame(height: 32 + 40 + (UIApplication.shared.safeAreaInsets.bottom > 0 ? 4 : 8))
                }
            }
            .onGeometryChange(for: CGSize.self, of: \.size) { viewportSize = $0 }
            .overlay(alignment: .bottom) { commentTools(proxy: proxy) }
            .onChange(of: infoLoadingStatus) { _, newStatus in
                if newStatus == .loaded, let tid = targetCommentID, !didAttemptScrollToTarget {
                     attemptScrollToComment(proxy: proxy, targetID: tid)
                }
            }
            .onChange(of: flatComments.count) { _, _ in
                if infoLoadingStatus == .loaded, let tid = targetCommentID, !didAttemptScrollToTarget {
                    attemptScrollToComment(proxy: proxy, targetID: tid)
                }
            }
            .onAppear {
                if infoLoadingStatus == .loaded, let tid = targetCommentID, !didAttemptScrollToTarget {
                    attemptScrollToComment(proxy: proxy, targetID: tid)
                }
            }
        }
    }
    
    @ViewBuilder
    private func commentsContentSectionWithScrollReader(proxyEnabled: Bool) -> some View {
        if proxyEnabled {
            ScrollViewReader { proxy in
                ScrollView {
                    commentsContentSection(scrollViewProxy: proxy)
                }
                .overlay(alignment: .bottom) { commentTools(proxy: proxy) }
                .onChange(of: infoLoadingStatus) { _, newStatus in
                    if newStatus == .loaded, let tid = targetCommentID, !didAttemptScrollToTarget {
                         attemptScrollToComment(proxy: proxy, targetID: tid)
                    }
                }
                .onChange(of: flatComments.count) { _, _ in
                    if infoLoadingStatus == .loaded, let tid = targetCommentID, !didAttemptScrollToTarget {
                        attemptScrollToComment(proxy: proxy, targetID: tid)
                    }
                }
                .onAppear {
                    if infoLoadingStatus == .loaded, let tid = targetCommentID, !didAttemptScrollToTarget {
                        attemptScrollToComment(proxy: proxy, targetID: tid)
                    }
                }
            }
        } else {
            commentsContentSection(scrollViewProxy: nil)
        }
    }

    @ViewBuilder
    private func commentsContentSection(scrollViewProxy: ScrollViewProxy?) -> some View {
        CommentsSection(
            flatComments: self.flatComments,
            totalCommentCount: self.totalCommentCount,
            status: self.infoLoadingStatus,
            uploaderName: self.item.user,
            previewLinkTarget: self.$previewLinkTarget,
            userProfileSheetTarget: self.$userProfileSheetTarget,
            isCommentCollapsed: self.isCommentCollapsed,
            toggleCollapseAction: self.toggleCollapseAction,
            showCommentInputAction: { parentId in self.showCommentInputAction(self.item.id, parentId) },
            targetCommentID: self.targetCommentID,
            onHighlightCompletedForCommentID: self.onHighlightCompletedForCommentID,
            onUpvoteComment: { commentId in self.upvoteCommentAction(commentId) },
            onDownvoteComment: { commentId in self.downvoteCommentAction(commentId) },
            navigator: commentNavigator
        )
        .onChange(of: flatComments.map(\.id), initial: true) { commentNavigator.setComments(flatComments) }
    }
    
    private func commentTools(proxy: ScrollViewProxy) -> some View {
        CommentToolsOverlay(
            navigator: commentNavigator,
            totalCommentCount: totalCommentCount,
            bottomObstruction: 32 + 40 + (UIApplication.shared.safeAreaInsets.bottom > 0 ? 4 : 8)
        ) { id in
            withAnimation { proxy.scrollTo(id, anchor: .top) }
        }
    }

    private func attemptScrollToComment(proxy: ScrollViewProxy?, targetID: Int) {
        guard let proxy = proxy else {
            DetailViewContent.logger.warning("AttemptScroll: ScrollViewProxy is nil.")
            return
        }
        guard flatComments.contains(where: { $0.id == targetID }) else {
            DetailViewContent.logger.info("AttemptScroll: Target comment ID \(targetID) not found in current flatComments. Scroll not attempted yet.")
            return
        }

        DetailViewContent.logger.info("Attempting to scroll to comment ID: \(targetID)")
        didAttemptScrollToTarget = true

        Task {
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation {
                proxy.scrollTo(targetID, anchor: .top)
            }
            DetailViewContent.logger.info("Scroll to comment ID \(targetID) requested with anchor: .top")
        }
    }
    
    func pausePlayerForSheet() {
        if playerManager.player?.timeControlStatus == .playing {
            wasPlayingBeforeAnySheet = true
            playerManager.player?.pause()
            DetailViewContent.logger.debug("Player paused because a sheet is about to open.")
        } else {
            wasPlayingBeforeAnySheet = false
            DetailViewContent.logger.debug("Player was not playing when sheet was triggered.")
        }
    }

    private func resumePlayerIfNeeded() {
        if wasPlayingBeforeAnySheet {
            let appIsActive = UIApplication.shared.applicationState == .active
            if item.isVideo, item.id == playerManager.playerItemID, !onWillBeginFullScreenCalledRecently, appIsActive {
                playerManager.requestPlay(for: item.id)
                DetailViewContent.logger.debug("Player resumed after sheet dismissed (not fullscreen, app active).")
            } else {
                DetailViewContent.logger.debug("Not resuming player: conditions not met (item not video/player changed, or fullscreen, or app not active).")
            }
        }
        wasPlayingBeforeAnySheet = false
    }
    private var onWillBeginFullScreenCalledRecently: Bool { false }

    var body: some View {
        ZStack {
            commentsWrapper
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                DetailViewContent.logger.debug("DetailViewContent for item \(item.id) appearing. TargetCommentID: \(targetCommentID ?? -1)")
                didAttemptScrollToTarget = false
            }
            .onDisappear {
                DetailViewContent.logger.debug("DetailViewContent for item \(item.id) disappearing.")
            }
            .confirmationDialog(
                "Wähle eine Aktion:", isPresented: $showingShareOptions, titleVisibility: .visible
            ) {
                Button("Medium teilen/speichern") {
                    Task { await prepareAndShareMedia() }
                }
                Button("Post-URL") {
                    let urlString = "https://pr0gramm.com/new/\(item.id)"
                    UIPasteboard.general.string = urlString
                    DetailViewContent.logger.info("Copied Post-Link to clipboard: \(urlString)")
                    triggerCopyFeedback(message: "Post-URL kopiert")
                }
                Button("Direkte Medien-URL") {
                    if let urlString = item.imageUrl?.absoluteString {
                        UIPasteboard.general.string = urlString
                        DetailViewContent.logger.info("Copied Media-Link to clipboard: \(urlString)")
                        triggerCopyFeedback(message: "Direkte Medien-URL kopiert")
                    } else {
                        DetailViewContent.logger.warning("Failed to copy Media-Link: URL was nil for item \(item.id)")
                    }
                }
            }
            .sheet(item: $itemToShare, onDismiss: {
                if let tempUrl = itemToShare?.temporaryFileUrlToDelete {
                    deleteTemporaryFile(at: tempUrl)
                }
                resumePlayerIfNeeded()
            }) { shareableItemWrapper in
                ShareSheet(activityItems: shareableItemWrapper.itemsToShare)
            }
            .onChange(of: targetCommentID) { _, newTargetID in
                DetailViewContent.logger.debug("targetCommentID in DetailViewContent changed to: \(newTargetID ?? -1). Resetting didAttemptScrollToTarget.")
                didAttemptScrollToTarget = false
            }
            .onChange(of: authService.votedTagStates) { _, _ in
                DetailViewContent.logger.trace("Detected change in authService.votedTagStates")
            }
            .sheet(isPresented: $showingAddTagSheet) {
                addTagSheetContent()
            }
            .sheet(item: $tagForSheetSearch, onDismiss: resumePlayerIfNeeded) { tappedTagTarget in
                 TagSearchViewWrapper(initialTag: tappedTagTarget.value, onNewTagSelected: { newTagFromSheet in
                     DetailViewContent.logger.info("Received new tag '\(newTagFromSheet)' from TagSearchViewWrapper. Updating tagForSheetSearch.")
                     pausePlayerForSheet()
                     self.tagForSheetSearch = SheetTagSearchTarget(value: newTagFromSheet)
                 })
                 .environment(settings)
                 .environment(authService)
             }
            
            // Visual Copy Feedback Overlay (Zentriert)
            if let message = copyFeedbackMessage {
                Text(message)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.black.opacity(0.85)).shadow(radius: 4))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .zIndex(100)
            }
        }
    }
    
    struct TagSearchViewWrapper: View {
        @State var currentTag: String
        let onNewTagSelected: (String) -> Void

        @State private var localPlayerManager = VideoPlayerManager()
        @Environment(AppSettings.self) var settings
        @Environment(AuthService.self) var authService

        init(initialTag: String, onNewTagSelected: @escaping (String) -> Void) {
            self._currentTag = State(initialValue: initialTag)
            self.onNewTagSelected = onNewTagSelected
            DetailViewContent.logger.debug("TagSearchViewWrapper init. initialTag: \(initialTag), onNewTagSelected closure is set.")
        }
        
        var body: some View {
            TagSearchView(
                currentSearchTag: $currentTag,
                onNewTagSelectedInSheet: { newTagClickedInSheet in
                    DetailViewContent.logger.debug("TagSearchViewWrapper: Tag '\(newTagClickedInSheet)' clicked inside sheet's PagedDetailView. Calling onNewTagSelected (outer callback).")
                    self.onNewTagSelected(newTagClickedInSheet)
                }
            )
                .task { localPlayerManager.configure(settings: settings) }
                .environment(localPlayerManager)
                .environment(settings)
                .environment(authService)
        }
    }

    /// On an iPhone in landscape, a video fills the screen. Tags and comments follow below it.
    private var fillsViewportWithVideo: Bool {
        item.isVideo && verticalSizeClass == .compact
    }

    private var mediaAspectRatio: CGFloat {
        if fillsViewportWithVideo, viewportSize.width > 0, viewportSize.height > 0 {
            return viewportSize.width / viewportSize.height
        }
        return guessAspectRatio() ?? 1.0
    }

    private func guessAspectRatio() -> CGFloat? {
        guard item.width > 0, item.height > 0 else { return 1.0 }
        return CGFloat(item.width) / CGFloat(item.height)
    }

    @ViewBuilder
    private func loginHintView() -> some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundColor(.accentColor)
            Text("Bitte logge dich ein, um Kommentare zu sehen.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .padding()
    }
}

// --- END OF COMPLETE FILE ---
