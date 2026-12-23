// Pr0gramm/Pr0gramm/Features/Views/Pr0Tok/UnlimitedStyleFeedView.swift
// --- START OF COMPLETE FILE ---

import SwiftUI
import os
import Kingfisher
import UIKit // Für UIPasteboard

// Datenmodell für die Übergabe an UnlimitedFeedItemView
struct UnlimitedFeedItemDataModel {
    let item: Item
    let displayedTags: [ItemTag]
    let totalTagCount: Int
    let comments: [ItemComment]
    let itemInfoStatus: InfoLoadingStatus
    let isFavorited: Bool
    let currentVote: Int
}

struct UnlimitedStyleFeedView: View {
    @Environment(AppSettings.self) var settings
    @Environment(AuthService.self) var authService
    @Environment(NavigationService.self) var navigationService

    @State private var playerManager: VideoPlayerManager
    @StateObject private var keyboardActionHandlerInstance = KeyboardActionHandler()

    @State var items: [Item] = []
    @State var errorMessage: String?
    @State var isLoadingFeed = false
    @State var canLoadMore = true
    @State var isLoadingMore = false
    @State private var showingFilterSheet = false
    @State private var navigationPath = NavigationPath()

    let apiService = APIService()
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "UnlimitedStyleFeedView")
    
    @State var activeItemID: Int? = nil
    @State var scrolledItemID: Int? = nil

    @State var cachedDetails: [Int: ItemsInfoResponse] = [:]
    @State var infoLoadingStatus: [Int: InfoLoadingStatus] = [:]
        
    @State private var tagForSearchSheet: String? = nil
    
    @State private var showingAllTagsSheet = false
    @State private var itemForTagSheet: Item? = nil

    @State var showingAddTagSheet = false
    @State var newTagTextForSheet = ""
    @State var addTagErrorForSheet: String? = nil
    @State var isAddingTagsInSheet: Bool = false
    
    @State private var fullscreenImageTarget: FullscreenImageTarget? = nil
    
    private let initialVisibleTagCountInItemView = 2
    @State var flagsUsedForLastItemsLoad: Int? = nil
    @State var feedTypeUsedForLastLoad: FeedType? = nil
    @State var hideSeenUsedForLastLoad: Bool? = nil
    @State var loggedInUsedForLastLoad: Bool? = nil
    @State var hadActiveContentFilterForLastLoad: Bool? = nil

    @State private var currentRefreshFeedTask: Task<Void, Never>? = nil
    @State private var debouncedRefreshTask: Task<Void, Never>? = nil

    @State private var itemIDForShareActions: Int? = nil
    @State private var isShareConfirmationDialogPresented: Bool = false
    @State var itemToShareWrapper: ShareableItemWrapper? = nil
    @State var isPreparingShareGlobal = false
    @State var sharePreparationErrorGlobal: String? = nil
    @State private var collectionSelectionSheetTarget: CollectionSelectionSheetTarget? = nil
    @State var isProcessingFavoriteGlobal: [Int: Bool] = [:]
    
    @State private var userProfileSheetUsername: String? = nil
    
    @State private var wasPlayingBeforeFullscreen: Bool = false
    @State private var isCurrentlyInSystemFullscreen: Bool = false
    @State private var wasPlayingBeforeAppSheet: Bool = false

    // Feedback States
    @State var copyFeedbackMessage: String? = nil

    let dummyStartItemID = -1
    func createDummyStartItem() -> Item {
        return Item(id: dummyStartItemID, promoted: nil, userId: 0, down: 0, up: 0, created: 0, image: "pr0tok.png", thumb: "pr0tok.png", fullsize: "pr0tok.png", preview: nil, width: 512, height: 512, audio: false, source: nil, flags: 1, user: "Pr0Tok", mark: 0, repost: false, variants: nil, subtitles: nil)
    }
    
    init() {
        let pm = VideoPlayerManager()
        _playerManager = State(wrappedValue: pm)
        _items = State(initialValue: [createDummyStartItem()])
        _activeItemID = State(initialValue: dummyStartItemID)
        _scrolledItemID = State(initialValue: dummyStartItemID)
        Self.logger.info("UnlimitedStyleFeedView init: PlayerManager created. Set initial items with dummy, active/scrolled to dummyID.")
    }
    
    // Helper, um das aktive Item zu bekommen
    private var currentActiveItem: Item? {
        guard let id = activeItemID else { return nil }
        return items.first(where: { $0.id == id })
    }

    private var errorAlertPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil && !isLoadingFeed },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            }
        )
    }

    private var currentErrorMessage: String {
        errorMessage ?? "Unbekannter Fehler"
    }

    private var tagSearchSheetPresented: Binding<Bool> {
        Binding(
            get: { tagForSearchSheet != nil },
            set: { isPresented in
                if !isPresented {
                    tagForSearchSheet = nil
                }
            }
        )
    }

    private var userProfileSheetPresented: Binding<Bool> {
        Binding(
            get: { userProfileSheetUsername != nil },
            set: { isPresented in
                if !isPresented {
                    userProfileSheetUsername = nil
                }
            }
        )
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                mainContentWithSheets // Ausgelagerter Inhalt
                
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
        .onAppear {
            playerManager.configure(settings: settings)
            keyboardActionHandlerInstance.selectNextAction = self.selectNextItem
            keyboardActionHandlerInstance.selectPreviousAction = self.selectPreviousItem
            keyboardActionHandlerInstance.seekForwardAction = playerManager.seekForward
            keyboardActionHandlerInstance.seekBackwardAction = playerManager.seekBackward
            Self.logger.info("UnlimitedStyleFeedView.onAppear - Konfiguration abgeschlossen.")
            
            let isInitialOrResetState = items.isEmpty || (items.count == 1 && items.first?.id == dummyStartItemID)
            
            if isInitialOrResetState && flagsUsedForLastItemsLoad == nil {
                 Self.logger.info("UnlimitedStyleFeedView.onAppear: Initial launch or full reset state. Active/Scrolled set to dummy.")
                 activeItemID = dummyStartItemID
                 scrolledItemID = dummyStartItemID
            } else if scrolledItemID == nil {
                 Self.logger.info("UnlimitedStyleFeedView.onAppear: scrolledItemID was nil, reset to activeItemID or dummyID.")
                 scrolledItemID = activeItemID ?? dummyStartItemID
            }
        }
        .task(id: "\(authService.isLoggedIn)-\(settings.apiFlags)-\(settings.hasActiveContentFilter)-\(settings.feedType.rawValue)-\(settings.hideSeenItems)-\(settings.excludedTags.map { "\($0.id.uuidString):\($0.isEnabled)" }.joined())") {
            guard !showingFilterSheet else {
                Self.logger.info("Filter sheet is open. Deferring feed refresh until dismissal.")
                return
            }

            guard !isCurrentlyInSystemFullscreen else {
                Self.logger.info("Task for parameter change skipped: Currently in system fullscreen.")
                return
            }

            let currentApiFlags = settings.apiFlags
            let currentFeedType = settings.feedType
            let currentHideSeen = settings.hideSeenItems
            let currentLoggedIn = authService.isLoggedIn
            let currentlyHasActiveContentFilter = settings.hasActiveContentFilter

            Self.logger.info("UnlimitedStyleFeedView .task triggered. Current ID: \(currentLoggedIn)-\(currentApiFlags)-\(currentFeedType.displayName)-\(currentHideSeen). Previous ID: \(loggedInUsedForLastLoad ?? false)-\(flagsUsedForLastItemsLoad ?? -1)-\(feedTypeUsedForLastLoad?.displayName ?? "nil")-\(hideSeenUsedForLastLoad ?? false)")

            let parametersActuallyChanged = (flagsUsedForLastItemsLoad != currentApiFlags ||
                                             feedTypeUsedForLastLoad != currentFeedType ||
                                             hideSeenUsedForLastLoad != currentHideSeen ||
                                             loggedInUsedForLastLoad != currentLoggedIn ||
                                             hadActiveContentFilterForLastLoad != currentlyHasActiveContentFilter)
            
            let isConsideredInitialLaunch = flagsUsedForLastItemsLoad == nil
            let performFullResetAndLoad = isConsideredInitialLaunch || parametersActuallyChanged

            if !performFullResetAndLoad && !(items.isEmpty || (items.count == 1 && items.first?.id == dummyStartItemID)) {
                 Self.logger.info("Task triggered, but no relevant parameters changed and items already loaded. Skipping feed reset and refresh.")
                 return
            }
            Self.logger.info("Parameters changed or initial load. Proceeding with task logic. PerformFullResetAndLoad: \(performFullResetAndLoad)")

            debouncedRefreshTask?.cancel()
            currentRefreshFeedTask?.cancel()
            
            if performFullResetAndLoad {
                playerManager.cleanupPlayer()
                await MainActor.run {
                    self.items = [createDummyStartItem()]
                    self.cachedDetails = [:]
                    self.infoLoadingStatus = [:]
                    self.activeItemID = dummyStartItemID
                    self.scrolledItemID = dummyStartItemID
                    self.errorMessage = nil
                    self.canLoadMore = true
                    self.isLoadingMore = false
                    self.isProcessingFavoriteGlobal = [:]
                }
                Self.logger.info("UI reset to dummy item before starting debounced refresh due to parameter change or initial load.")
            }

            debouncedRefreshTask = Task {
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else {
                        Self.logger.info("Debounced refresh task was cancelled during sleep.")
                        return
                    }
                    
                    if self.isLoadingFeed && !performFullResetAndLoad {
                         Self.logger.info("Debounced refresh: isLoadingFeed is true (and no full reset), skipping.")
                         return
                    }

                    Self.logger.info("Starting new debounced refresh task.")
                    currentRefreshFeedTask = Task {
                        if Task.isCancelled {
                            Self.logger.info("Actual refresh (from debounced) was cancelled before starting.")
                            return
                        }
                        await refreshItems()
                    }
                } catch is CancellationError {
                    Self.logger.info("Debounced refresh task (outer) was cancelled.")
                } catch {
                    Self.logger.error("Error in debounced refresh task sleep: \(error.localizedDescription)")
                }
            }
        }
        .onDisappear {
            Self.logger.info("UnlimitedStyleFeedView.onDisappear.")
            if !isCurrentlyInSystemFullscreen {
                playerManager.cleanupPlayer()
                Self.logger.info("Player cleaned up because view disappeared and not in system fullscreen.")
            } else {
                Self.logger.info("Player NOT cleaned up on disappear: Currently in system fullscreen.")
            }
            currentRefreshFeedTask?.cancel()
            debouncedRefreshTask?.cancel()
        }
        .onChange(of: activeItemID) { oldValue, newValue in
            guard let newActiveID = newValue, newActiveID != dummyStartItemID else { return }
            guard let currentIndex = items.firstIndex(where: { $0.id == newActiveID }) else {
                Self.logger.warning("activeItemID \(newActiveID) changed, but not found in items. Cannot preload.")
                return
            }

            settings.recordLastViewedPost(id: newActiveID)

            Self.logger.info("Active item changed to ID: \(newActiveID) at index \(currentIndex). Initiating preloading for N+1 and N+2.")

            let nextIndex = currentIndex + 1
            if nextIndex < items.count && items[nextIndex].id != dummyStartItemID {
                let itemToPreloadNext = items[nextIndex]
                Task {
                    Self.logger.debug("Preloading details for N+1: Item ID \(itemToPreloadNext.id)")
                    await loadItemDetailsIfNeeded(for: itemToPreloadNext)
                }
            }

            let overNextIndex = currentIndex + 2
            if overNextIndex < items.count && items[overNextIndex].id != dummyStartItemID {
                let itemToPreloadOverNext = items[overNextIndex]
                Task {
                    Self.logger.debug("Preloading details for N+2: Item ID \(itemToPreloadOverNext.id)")
                    await loadItemDetailsIfNeeded(for: itemToPreloadOverNext)
                }
            }
        }
    }

    // --- Ausgelagerter ViewBuilder für den Hauptinhalt und die Sheets ---
    @ViewBuilder
    private var mainContentWithSheets: some View {
        VStack(spacing: 0) {
            feedControls
            feedContent
        }
        .navigationTitle("pr0Tok")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    Task {
                        // ... (Refresh-Logik wie zuvor)
                        Self.logger.info("Refresh button tapped for UnlimitedStyleFeedView.")
                        debouncedRefreshTask?.cancel()
                        currentRefreshFeedTask?.cancel()
                        playerManager.cleanupPlayer()
                        await MainActor.run {
                            self.items = [createDummyStartItem()]
                            self.activeItemID = dummyStartItemID
                            self.scrolledItemID = dummyStartItemID
                            // ... weitere Resets
                        }
                        currentRefreshFeedTask = Task { await refreshItems() }
                    }
                } label: { Label("Aktualisieren", systemImage: "arrow.clockwise.circle") }
                .disabled(isLoadingFeed)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showingFilterSheet = true } label: { Label("Filter", systemImage: "line.3.horizontal.decrease.circle") }
            }
        }
        // Sheets nacheinander, nicht verschachtelt
        .sheet(isPresented: $showingFilterSheet, onDismiss: refreshFeedAfterFilterDismissal) {
            FilterView(relevantFeedTypeForFilterBehavior: settings.feedType, hideFeedOptions: false, hideSeenItemsToggleContext: .feed)
                .environment(settings)
                .environment(authService)
        }
        .onChange(of: showingFilterSheet) { if $1 { pausePlayerForAppSheet(activeItem: currentActiveItem) } }

        .sheet(isPresented: tagSearchSheetPresented, onDismiss: { tagForSearchSheet = nil; resumePlayerAfterAppSheet(activeItem: currentActiveItem) }) {
            if let tag = tagForSearchSheet {
                NavigationStack {
                    TagSearchView(currentSearchTag: .constant(tag))
                        .environment(settings)
                        .environment(authService)
                        .navigationTitle("\(tag)")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .onChange(of: tagForSearchSheet) { if $1 != nil { pausePlayerForAppSheet(activeItem: currentActiveItem) } }

        .sheet(item: $itemForTagSheet, onDismiss: { itemForTagSheet = nil; resumePlayerAfterAppSheet(activeItem: currentActiveItem) }) { itemToShowTagsFor in
            AllTagsSheetView( item: itemToShowTagsFor, cachedDetails: $cachedDetails, infoLoadingStatus: $infoLoadingStatus,
                onTagTapped: { tagString in
                    self.itemForTagSheet = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(100))
                        pausePlayerForAppSheet(activeItem: currentActiveItem)
                        self.tagForSearchSheet = tagString
                    }
                },
                onUpvoteTag: { tagId in Task { await handleTagVoteTap(tagId: tagId, voteType: 1) } },
                onDownvoteTag: { tagId in Task { await handleTagVoteTap(tagId: tagId, voteType: -1) } },
                onRetryLoadDetails: { Task { await loadItemDetailsIfNeeded(for: itemToShowTagsFor, forceReload: true)} },
                onShowAddTagSheet: {
                    self.itemForTagSheet = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(100))
                        pausePlayerForAppSheet(activeItem: currentActiveItem)
                        self.newTagTextForSheet = ""
                        self.addTagErrorForSheet = nil
                        self.isAddingTagsInSheet = false
                        self.showingAddTagSheet = true
                    }
                }
            )
            .environment(settings)
            .environment(authService)
        }
        .onChange(of: itemForTagSheet) { if $1 != nil { pausePlayerForAppSheet(activeItem: currentActiveItem) } }
            
        .sheet(isPresented: $showingAddTagSheet, onDismiss: { resumePlayerAfterAppSheet(activeItem: currentActiveItem) }) { addTagSheetContent() }
        .onChange(of: showingAddTagSheet) { if $1 { pausePlayerForAppSheet(activeItem: currentActiveItem) } }

        .sheet(item: $fullscreenImageTarget) { (target: FullscreenImageTarget) in
            FullscreenImageView(item: target.item)
        }
            
        .sheet(item: $itemToShareWrapper, onDismiss: {
            if let tempUrl = itemToShareWrapper?.temporaryFileUrlToDelete { deleteTemporaryFile(at: tempUrl) }
            resumePlayerAfterAppSheet(activeItem: currentActiveItem)
        }) { shareableItemWrapper in
            ShareSheet(activityItems: shareableItemWrapper.itemsToShare)
        }
            
        .sheet(item: $collectionSelectionSheetTarget, onDismiss: { resumePlayerAfterAppSheet(activeItem: currentActiveItem) }) { target in
            CollectionSelectionView(item: target.item, onCollectionSelected: { selectedCollection in Task { await addActiveItemToSelectedCollection(collection: selectedCollection) } } )
                .environment(authService)
                .environment(settings)
                .presentationDetents([.medium, .large])
        }
        .onChange(of: collectionSelectionSheetTarget) { if $1 != nil { pausePlayerForAppSheet(activeItem: currentActiveItem) } }
            
        .sheet(isPresented: userProfileSheetPresented, onDismiss: { resumePlayerAfterAppSheet(activeItem: currentActiveItem) }) {
            if let usernameToDisplay = userProfileSheetUsername {
                UserProfileSheetView(username: usernameToDisplay)
                    .environment(authService)
                    .environment(settings)
                    .environment(playerManager)
            }
        }
        .onChange(of: userProfileSheetUsername) { if $1 != nil { pausePlayerForAppSheet(activeItem: currentActiveItem) } }
        .alert("Fehler", isPresented: errorAlertPresented) {
             Button("OK") { errorMessage = nil }
        } message: { Text(currentErrorMessage) }
        .confirmationDialog( "Teilen & Kopieren", isPresented: $isShareConfirmationDialogPresented, presenting: itemIDForShareActions ) { itemIDForDialogActions in
            Button("Medium teilen/speichern") { Task { await prepareAndShareMedia(for: itemIDForDialogActions) } }
            Button("Post-URL") { copyPostLink(for: itemIDForDialogActions) }
            Button("Direkte Medien-URL") { copyMediaLink(for: itemIDForDialogActions) }
        } message: { _ in Text("Wähle eine Aktion:") }
        .onChange(of: isShareConfirmationDialogPresented) { _, newValue in
            if !newValue && itemToShareWrapper == nil {
                resumePlayerAfterAppSheet(activeItem: currentActiveItem)
            }
        }
    }

    // --- Player Pause/Resume Logik mit Parameter ---
    private func handleWillBeginFullscreen() {
        Self.logger.info("handleWillBeginFullscreen called.")
        if let activeItem = self.currentActiveItem, activeItem.isVideo { // Sicherer Zugriff
            self.wasPlayingBeforeFullscreen = playerManager.player?.timeControlStatus == .playing
        } else {
            self.wasPlayingBeforeFullscreen = false
        }
        self.isCurrentlyInSystemFullscreen = true
    }

    private func handleWillEndFullscreen() {
        Self.logger.info("handleWillEndFullscreen called.")
        self.isCurrentlyInSystemFullscreen = false
        if self.wasPlayingBeforeFullscreen {
            if let activeItem = self.currentActiveItem, activeItem.isVideo { // Sicherer Zugriff
                playerManager.setupPlayerIfNeeded(for: activeItem, isFullscreen: false, isSheetPlayer: false)
                Task {
                    try? await Task.sleep(for: .milliseconds(100))
                    if playerManager.playerItemID == activeItem.id && playerManager.player?.timeControlStatus != .playing {
                        Self.logger.info("Attempting to resume player for item \(activeItem.id) after exiting fullscreen.")
                        playerManager.requestPlay(for: activeItem.id)
                    }
                }
            }
        }
        self.wasPlayingBeforeFullscreen = false
    }

    private func pausePlayerForAppSheet(activeItem: Item?) {
        guard let currentItem = activeItem,
              currentItem.isVideo,
              playerManager.playerItemID == currentItem.id,
              playerManager.player?.timeControlStatus == .playing,
              !isCurrentlyInSystemFullscreen
        else {
            wasPlayingBeforeAppSheet = false
            Self.logger.trace("pausePlayerForAppSheet: Conditions not met for item \(activeItem?.id ?? -1), not pausing. isCurrentlyInSystemFullscreen: \(isCurrentlyInSystemFullscreen)")
            return
        }
        playerManager.player?.pause()
        wasPlayingBeforeAppSheet = true
        Self.logger.info("Player paused for app sheet presentation (item: \(currentItem.id)).")
    }

    private func refreshFeedAfterFilterDismissal() {
        wasPlayingBeforeAppSheet = false
        debouncedRefreshTask?.cancel()
        currentRefreshFeedTask?.cancel()
        playerManager.cleanupPlayer()
        currentRefreshFeedTask = Task { @MainActor in
            await refreshItems()
        }
    }

    private func resumePlayerAfterAppSheet(activeItem: Item?) {
        if wasPlayingBeforeAppSheet {
            guard let currentItem = activeItem,
                  currentItem.isVideo,
                  playerManager.playerItemID == currentItem.id,
                  !isCurrentlyInSystemFullscreen
            else {
                wasPlayingBeforeAppSheet = false
                Self.logger.debug("Not resuming player after app sheet: Conditions not met. ActiveItem ID: \(activeItem?.id ?? -1), isVideo: \(activeItem?.isVideo ?? false), PlayerItemID: \(playerManager.playerItemID ?? -1), SystemFS: \(isCurrentlyInSystemFullscreen)")
                return
            }
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                if self.activeItemID == currentItem.id && playerManager.playerItemID == currentItem.id && !self.isCurrentlyInSystemFullscreen {
                    playerManager.requestPlay(for: currentItem.id)
                    Self.logger.info("Player resumed after app sheet dismissal (item: \(currentItem.id)).")
                } else {
                    Self.logger.debug("Not resuming player after app sheet (post-delay check): Conditions changed. Active: \(self.activeItemID ?? -1), PlayerItemID: \(playerManager.playerItemID ?? -1), SystemFS: \(self.isCurrentlyInSystemFullscreen)")
                }
            }
        }
        wasPlayingBeforeAppSheet = false
    }
    
    @ViewBuilder
    private var feedControls: some View {
        @Bindable var settings = settings
        Picker("Feed Typ", selection: $settings.feedType) {
            ForEach(FeedType.allCases) { type in
                Text(type.displayName).tag(type)
            }
        }
        .pickerStyle(.segmented)
        .padding()
    }

    @ViewBuilder
    private var feedContent: some View {
        if isLoadingFeed && items.count <= 1 && (items.first?.id == dummyStartItemID || items.isEmpty) {
            ProgressView("Lade Feed...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = errorMessage, items.count <= 1 && (items.first?.id == dummyStartItemID || items.isEmpty) {
            VStack {
                Text(error).foregroundColor(.red)
                Button("Erneut versuchen") { Task { await refreshItems() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if items.count <= 1 && !isLoadingFeed && errorMessage == nil && (items.first?.id == dummyStartItemID || items.isEmpty) {
             VStack {
                 if items.first?.id == dummyStartItemID {
                     let dummyData = prepareItemDataModel(for: items.first!)
                     UnlimitedFeedItemView(
                         itemData: dummyData,
                         playerManager: playerManager,
                         keyboardActionHandlerForVideo: keyboardActionHandlerInstance,
                         isActive: activeItemID == dummyStartItemID,
                         isDummyItem: true,
                         onToggleShowAllTags: {}, onUpvoteTag: {_ in }, onDownvoteTag: {_ in }, onTagTapped: {_ in }, onRetryLoadDetails: {}, onShowAddTagSheet: {},
                         onShowFullscreenImage: { _ in },
                         onToggleFavorite: {},
                         onShowCollectionSelection: {},
                         onShareTapped: {},
                         isProcessingFavorite: false,
                         onShowUserProfile: { _ in },
                         onWillBeginFullScreenPr0Tok: handleWillBeginFullscreen,
                         onWillEndFullScreenPr0Tok: handleWillEndFullscreen,
                         onUpvoteItem: {},
                         onDownvoteItem: {},
                         onWillPresentCommentSheet: { pausePlayerForAppSheet(activeItem: currentActiveItem) },
                         onDidDismissCommentSheet: { resumePlayerAfterAppSheet(activeItem: currentActiveItem) }
                     )
                     .frame(height: 200)
                 }
                Text(settings.hideSeenItems ? "Keine neuen Posts, die den Filtern entsprechen." : "Keine Posts für die aktuellen Filter gefunden.")
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geometry in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            let itemData = prepareItemDataModel(for: item)
                            
                            UnlimitedFeedItemView(
                                itemData: itemData,
                                playerManager: playerManager,
                                keyboardActionHandlerForVideo: keyboardActionHandlerInstance,
                                isActive: activeItemID == item.id,
                                isDummyItem: item.id == dummyStartItemID,
                                onToggleShowAllTags: {
                                    if item.id != dummyStartItemID {
                                        pausePlayerForAppSheet(activeItem: item)
                                        self.itemForTagSheet = item
                                    }
                                },
                                onUpvoteTag: { tagId in Task { await handleTagVoteTap(tagId: tagId, voteType: 1) } },
                                onDownvoteTag: { tagId in Task { await handleTagVoteTap(tagId: tagId, voteType: -1) } },
                                onTagTapped: { tagString in
                                    pausePlayerForAppSheet(activeItem: item)
                                    self.tagForSearchSheet = tagString
                                },
                                onRetryLoadDetails: {
                                    Task { await loadItemDetailsIfNeeded(for: item, forceReload: true) }
                                },
                                onShowAddTagSheet: {
                                    pausePlayerForAppSheet(activeItem: item)
                                    newTagTextForSheet = ""
                                    addTagErrorForSheet = nil
                                    isAddingTagsInSheet = false
                                    showingAddTagSheet = true
                                },
                                onShowFullscreenImage: { tappedItem in
                                    if !tappedItem.isVideo {
                                        self.fullscreenImageTarget = FullscreenImageTarget(item: tappedItem)
                                    }
                                },
                                onToggleFavorite: {
                                    if item.id != dummyStartItemID {
                                        Task { await toggleFavoriteForActiveItem() }
                                    }
                                },
                                onShowCollectionSelection: {
                                    Self.logger.debug("onShowCollectionSelection callback TRIGGERED in UnlimitedStyleFeedView for item.id \(item.id). Current activeItemID: \(String(describing: self.activeItemID))")
                                    let itemForSheetAction: Item?
                                    if let activeId = self.activeItemID, activeId != dummyStartItemID,
                                       let currentItemFromState = self.items.first(where: { $0.id == activeId }) {
                                        itemForSheetAction = currentItemFromState
                                    } else if item.id != dummyStartItemID {
                                        itemForSheetAction = item
                                    } else {
                                        itemForSheetAction = nil
                                    }
                                    
                                    if let finalItemForSheet = itemForSheetAction {
                                        Self.logger.info("Setting collectionSelectionSheetTarget for item \(finalItemForSheet.id).")
                                        pausePlayerForAppSheet(activeItem: finalItemForSheet)
                                        self.collectionSelectionSheetTarget = CollectionSelectionSheetTarget(item: finalItemForSheet)
                                    } else {
                                        Self.logger.warning("onShowCollectionSelection: Could not determine item for collection sheet. activeItemID: \(String(describing: self.activeItemID)), cell's item.id: \(item.id)")
                                    }
                                },
                                onShareTapped: {
                                    if item.id != dummyStartItemID {
                                        pausePlayerForAppSheet(activeItem: item)
                                        self.itemIDForShareActions = item.id
                                        self.isShareConfirmationDialogPresented = true
                                        self.sharePreparationErrorGlobal = nil
                                    }
                                },
                                isProcessingFavorite: isProcessingFavoriteGlobal[item.id] ?? false,
                                onShowUserProfile: { username in
                                    Self.logger.info("Request to show profile for \(username) from item \(item.id)")
                                    pausePlayerForAppSheet(activeItem: item)
                                    self.userProfileSheetUsername = username
                                },
                                onWillBeginFullScreenPr0Tok: handleWillBeginFullscreen,
                                onWillEndFullScreenPr0Tok: handleWillEndFullscreen,
                                onUpvoteItem: { Task { await handleItemVoteTap(voteType: 1) } },
                                onDownvoteItem: { Task { await handleItemVoteTap(voteType: -1) } },
                                onWillPresentCommentSheet: { pausePlayerForAppSheet(activeItem: item) },
                                onDidDismissCommentSheet: { resumePlayerAfterAppSheet(activeItem: item) }
                            )
                            .id(item.id)
                            .frame(height: geometry.size.height)
                            .onAppear {
                                if item.id != dummyStartItemID && item.id == items.last?.id && canLoadMore && !isLoadingMore && !isLoadingFeed {
                                    Task { await loadMoreItems() }
                                }
                            }
                            .scrollTransition(axis: .vertical) { content, phase in
                                content
                                    .opacity(phase.isIdentity ? 1.0 : 0.7)
                                    .scaleEffect(phase.isIdentity ? 1.0 : 0.9)
                            }
                        }
                        if isLoadingMore {
                            ProgressView("Lade mehr...")
                                .frame(maxWidth: .infinity)
                                .frame(height: 100)
                                .padding()
                        }
                    }
                    .scrollTargetLayout()
                }
                .frame(height: geometry.size.height)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                .scrollIndicators(.hidden)
                .background(KeyCommandView(handler: keyboardActionHandlerInstance))
                .scrollPosition(id: $scrolledItemID)
                .onChange(of: scrolledItemID) { oldValue, newValue in
                    guard let newId = newValue else { return }
                    
                    if newId == dummyStartItemID {
                        if activeItemID != dummyStartItemID {
                            playerManager.cleanupPlayer()
                            activeItemID = newId
                            Self.logger.info("Scrolled to dummy start item. Player cleaned.")
                        }
                        return
                    }
                    
                    if let index = items.firstIndex(where: { $0.id == newId }) {
                        let currentItemFromScroll = items[index]
                        let previousActiveItemID = activeItemID
                        activeItemID = currentItemFromScroll.id

                        if oldValue != newId || (oldValue == nil && newId != items.first(where: {$0.id != dummyStartItemID})?.id && previousActiveItemID == nil) {
                            if currentItemFromScroll.id != dummyStartItemID {
                                settings.markItemAsSeen(id: currentItemFromScroll.id, nonce: authService.userNonce)
                            }
                        }
                        
                        if currentItemFromScroll.id != dummyStartItemID && !isCurrentlyInSystemFullscreen {
                            playerManager.setupPlayerIfNeeded(for: currentItemFromScroll, isFullscreen: false, isSheetPlayer: false)
                            
                            if currentItemFromScroll.isVideo && activeItemID == currentItemFromScroll.id {
                                if previousActiveItemID != currentItemFromScroll.id || playerManager.player?.timeControlStatus != .playing {
                                    Task {
                                        try? await Task.sleep(for: .milliseconds(250))
                                        guard self.activeItemID == currentItemFromScroll.id, let player = playerManager.player, !self.isCurrentlyInSystemFullscreen else {
                                            Self.logger.debug("Player start skipped for item \(currentItemFromScroll.id): activeItemID changed, player nil, or in fullscreen during delay.")
                                            return
                                        }
                                        if player.status == .readyToPlay {
                                            playerManager.requestPlay(for: currentItemFromScroll.id)
                                            Self.logger.info("Explicitly started player for (newly) active video item \(currentItemFromScroll.id) after delay and status check.")
                                        } else {
                                            Self.logger.warning("Player for item \(currentItemFromScroll.id) not readyToPlay. Status: \(String(describing: player.status)). Play command might not be effective immediately.")
                                            playerManager.requestPlay(for: currentItemFromScroll.id)
                                        }
                                    }
                                }
                            }
                            Self.logger.info("Scrolled to item \(currentItemFromScroll.id), setting active. Details loading will be initiated by activeItemID change.")
                        } else if isCurrentlyInSystemFullscreen {
                            Self.logger.info("Scrolled to item \(currentItemFromScroll.id) but currently in system fullscreen. Player setup deferred.")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Spacer für die native TabView Tab-Bar
                Color.clear
                    .frame(height: 0) // iOS fügt automatisch den korrekten Safe Area ein
            }
        }
    }

    private func prepareItemDataModel(for item: Item) -> UnlimitedFeedItemDataModel {
        let isFavoritedState = authService.favoritedItemIDs.contains(item.id)
        let currentVoteState = authService.votedItemStates[item.id] ?? 0

        if item.id == dummyStartItemID {
            return UnlimitedFeedItemDataModel(
                item: item,
                displayedTags: [],
                totalTagCount: 0,
                comments: [],
                itemInfoStatus: .loaded,
                isFavorited: false,
                currentVote: 0
            )
        }

        let details = cachedDetails[item.id]
        let allItemTags = details?.tags.sorted { $0.confidence > $1.confidence } ?? []
        let tagsForDisplayLogic = Array(allItemTags.prefix(initialVisibleTagCountInItemView))

        let commentsToDisplay = details?.comments ?? []
        let currentInfoStatus = infoLoadingStatus[item.id] ?? .idle

        return UnlimitedFeedItemDataModel(
            item: item,
            displayedTags: tagsForDisplayLogic,
            totalTagCount: allItemTags.count,
            comments: commentsToDisplay,
            itemInfoStatus: currentInfoStatus,
            isFavorited: isFavoritedState,
            currentVote: currentVoteState
        )
    }
    
    private func selectNextItem() {
        guard let currentActiveID = activeItemID, let currentIndexInAllItems = items.firstIndex(where: { $0.id == currentActiveID }) else { return }
        
        var nextRealItemIndex = currentIndexInAllItems + 1
        while nextRealItemIndex < items.count && items[nextRealItemIndex].id == dummyStartItemID {
            nextRealItemIndex += 1
        }

        if nextRealItemIndex < items.count {
            let nextItemID = items[nextRealItemIndex].id
            scrolledItemID = nextItemID
            Self.logger.debug("Keyboard: selectNextItem, scrolling to \(nextItemID)")
        } else if let lastRealItem = items.last(where: {$0.id != dummyStartItemID}), currentActiveID != lastRealItem.id {
            scrolledItemID = lastRealItem.id
            Self.logger.debug("Keyboard: selectNextItem (at end), scrolling to last real item \(lastRealItem.id)")
        }
    }

    private func selectPreviousItem() {
        guard let currentActiveID = activeItemID, let currentIndexInAllItems = items.firstIndex(where: { $0.id == currentActiveID }) else { return }
        
        var prevRealItemIndex = currentIndexInAllItems - 1
        while prevRealItemIndex >= 0 && items[prevRealItemIndex].id == dummyStartItemID {
            prevRealItemIndex -= 1
        }

        if prevRealItemIndex >= 0 {
            let previousItemID = items[prevRealItemIndex].id
            scrolledItemID = previousItemID
            Self.logger.debug("Keyboard: selectPreviousItem, scrolling to \(previousItemID)")
        } else if let firstRealItem = items.first(where: {$0.id != dummyStartItemID}), currentActiveID != firstRealItem.id {
             scrolledItemID = firstRealItem.id
             Self.logger.debug("Keyboard: selectPreviousItem (at start), scrolling to first real item \(firstRealItem.id)")
        }
    }

}

#Preview {
    let settings = AppSettings()
    let authService = AuthService(appSettings: settings)
    let navigationService = NavigationService()
    settings.enableUnlimitedStyleFeed = true
    
    return UnlimitedStyleFeedView()
        .environment(settings)
        .environment(authService)
        .environment(navigationService)
}
// --- END OF COMPLETE FILE ---
