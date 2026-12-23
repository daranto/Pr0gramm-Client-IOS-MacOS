// Pr0gramm/Pr0gramm/Features/Views/FeedView.swift
// --- KORRIGIERTE VERSION ---

import SwiftUI
import os
import Kingfisher

// --- OPTIMIERUNG: Equatable für bessere Render-Performance ---
struct FeedItemThumbnail: View, Equatable {
    let item: Item
    let isSeen: Bool
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "FeedItemThumbnail")

    static func == (lhs: FeedItemThumbnail, rhs: FeedItemThumbnail) -> Bool {
        return lhs.item.id == rhs.item.id && lhs.item.isPinned == rhs.item.isPinned && lhs.isSeen == rhs.isSeen
    }

    var body: some View {

        ZStack(alignment: .topTrailing) {
            KFImage(item.thumbnailUrl)
                .placeholder { Rectangle().fill(Material.ultraThin).overlay(ProgressView()) }
                .onFailure { error in FeedItemThumbnail.logger.error("KFImage fail \(item.id): \(error.localizedDescription)") }
                .cancelOnDisappear(true)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .aspectRatio(1.0, contentMode: .fit)
                .background(Material.ultraThin)
                .clipShape(.rect(cornerRadius: 5))
            
            if isSeen {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.accentColor)
                    .font(.system(size: 18))
                    .padding(4)
            }
        }
        .overlay(alignment: .topLeading) {
            if item.isPinned {
                PinnedBadge()
            }
        }
        .thumbnailAccessibility(for: item, isSeen: isSeen)
    }
}

/// Marks pinned posts in thumbnail grids.
struct PinnedBadge: View {
    var body: some View {
        Image(systemName: "pin.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .orange)
            .font(.system(size: 18))
            .padding(4)
            .accessibilityLabel("Angepinnt")
    }
}

/// Navigation value for the post reopened at launch when it is no longer part of the loaded feed.
private struct ResumedFeedDestination: Hashable {}

struct FeedView: View {
    let popToRootTrigger: UUID
    @Environment(AppSettings.self) private var appSettings
    @Environment(AuthService.self) var authService
    
    @State private var items: [Item] = []
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var canLoadMore = true
    @State private var isLoadingMore = false
    @State private var showNoFilterMessage = false
    @State private var showingFilterSheet = false
    @State private var navigationPath = NavigationPath()
    @State private var didLoadInitially = false
    @State private var feedAnimationGeneration = 0
    @GestureState private var pullRefreshDistance: CGFloat = 0
    @Namespace private var feedItemNamespace
    
    @State private var playerManager = VideoPlayerManager()
    @State private var refreshTask: Task<Void, Never>?
    
    @State private var nextOlderThanIdForApiCall: Int?

    // Separate list starting at the reopened post, so the grid keeps showing the current feed.
    @State private var resumedItems: [Item] = []
    @State private var resumedNextOlderThanId: Int?
    @State private var canLoadMoreResumed = true
    @State private var isLoadingMoreResumed = false

    private let apiService = APIService()
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "FeedView")

    private let initialLoadDelay: Duration = .milliseconds(300)
    private let refreshIndicatorDelay: Duration = .milliseconds(250)
    private let preloadRowsAhead: Int = 5
    private let pullRefreshThreshold: CGFloat = 70
    private var feedUpdateAnimation: Animation {
        .spring(response: 0.48, dampingFraction: 0.9, blendDuration: 0.12)
    }

    private func feedSnakeAnimation(for index: Int) -> Animation {
        let columns = max(1, gridColumns.count)
        let row = index / columns
        let column = index % columns
        let snakeColumn = row.isMultiple(of: 2) ? column : max(0, columns - 1 - column)
        let delay = min(Double(row) * 0.045 + Double(snakeColumn) * 0.012, 0.34)
        return feedUpdateAnimation.delay(delay)
    }
    
    // --- KORREKTUR: Zurück zur berechneten Eigenschaft ---
    // Dies stellt sicher, dass die View neu gezeichnet wird, wenn sich die gridSize in den Einstellungen ändert.
    private var gridColumns: [GridItem] {
        let isMac = ProcessInfo.processInfo.isiOSAppOnMac
        let currentHorizontalSizeClass: UserInterfaceSizeClass? = isMac ? .regular : .compact
        let numberOfColumns = appSettings.gridSize.columns(for: currentHorizontalSizeClass, isMac: isMac)
        let minItemWidth: CGFloat = isMac ? 400 : (numberOfColumns <= 3 ? 100 : 80)
        return Array(repeating: GridItem(.adaptive(minimum: minItemWidth), spacing: 3), count: numberOfColumns)
    }

    var body: some View {
        @Bindable var settings = appSettings
        NavigationStack(path: $navigationPath) {
            ZStack {
                // Basis-Content der den ganzen Screen füllt
                Rectangle()
                    .fill(Color.clear)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // Eigentlicher Content
                feedContentView

                pullToRefreshHintOverlay
                
                // Header-Bar als fixiertes Overlay oben
                VStack {
                    headerControls
                        .ignoresSafeArea(edges: .horizontal)
                    Spacer()
                }
            }
            .sheet(isPresented: $showingFilterSheet, onDismiss: triggerRefreshTask) {
                 FilterView(relevantFeedTypeForFilterBehavior: appSettings.feedType, hideFeedOptions: true, hideSeenItemsToggleContext: .feed)
                     .environment(appSettings)
                     .environment(authService)
            }
            .alert("Fehler", isPresented: .constant(errorMessage != nil && !isLoading)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Unbekannter Fehler")
            }
            .navigationDestination(for: Item.self) { destinationItem in
                if let index = items.firstIndex(where: { $0.id == destinationItem.id }) {
                    PagedDetailView(
                        items: $items,
                        selectedIndex: index,
                        playerManager: playerManager,
                        loadMoreAction: loadMoreItems,
                        onItemShown: { appSettings.recordLastViewedPost(id: $0.id) }
                    )
                } else {
                    Text("Fehler: Item nicht im aktuellen Feed gefunden.")
                }
            }
            .navigationDestination(for: ResumedFeedDestination.self) { _ in
                PagedDetailView(
                    items: $resumedItems,
                    selectedIndex: 0,
                    playerManager: playerManager,
                    loadMoreAction: loadMoreResumedItems,
                    onItemShown: { appSettings.recordLastViewedPost(id: $0.id) }
                )
            }
            .onChange(of: appSettings.feedType) { _, _ in triggerRefreshTask() }
            .task {
                 FeedView.logger.debug("FeedView task started.")
                 playerManager.configure(settings: appSettings)
                 if !didLoadInitially {
                     FeedView.logger.info("FeedView task: Initial load required.")
                     try? await Task.sleep(for: initialLoadDelay)
                     guard !Task.isCancelled else { return }
                     await refreshItems()
                     await resumeLastPostIfNeeded()
                 }
             }
            .onDisappear {
                refreshTask?.cancel()
            }
            .onChange(of: popToRootTrigger) {
                if !navigationPath.isEmpty { navigationPath = NavigationPath() }
            }
        }
    }
    
    // MARK: - View Components

    @ViewBuilder
    private var headerControls: some View {
        @Bindable var settings = appSettings
        if #available(iOS 26.0, *) {
            // Liquid Glass Design für iOS 26+ - mit vergrößertem Rahmen und runderen Ecken
            HStack(spacing: 8) {
                Picker("Feed Typ", selection: $settings.feedType) {
                    ForEach(FeedType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
                
                // Filter Button mit Liquid Glass Hintergrund
                Button { showingFilterSheet = true } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(Circle()) // KORREKTUR: Macht den gesamten Kreis klickbar
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        } else {
            // Elegantes Design für iOS < 26 - mit vergrößertem Rahmen und runderen Ecken
            HStack(spacing: 8) {
                Picker("Feed Typ", selection: $settings.feedType) {
                    ForEach(FeedType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                
                // Filter Button mit Material Hintergrund
                Button { showingFilterSheet = true } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
                .contentShape(Circle()) // KORREKTUR: Macht den gesamten Kreis klickbar
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder private var feedContentView: some View {
        if showNoFilterMessage {
            noFilterContentView
        } else if isLoading && items.isEmpty {
            ProgressView("Lade...").frame(maxHeight: .infinity)
        } else if items.isEmpty && !isLoading && errorMessage == nil {
             let message = appSettings.hideSeenItems ? "Keine neuen Posts, die den Filtern entsprechen." : "Keine Posts für die aktuellen Filter gefunden."
             Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
        } else {
            scrollViewContent
        }
    }

    private var scrollViewContent: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    NavigationLink(value: item) {
                        FeedItemThumbnail(item: item, isSeen: appSettings.seenItemIDs.contains(item.id))
                    }
                    .buttonStyle(.plain)
                    .matchedGeometryEffect(id: item.id, in: feedItemNamespace)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .scale(scale: 0.94).combined(with: .opacity)))
                    .animation(feedSnakeAnimation(for: index), value: feedAnimationGeneration)
                    .onAppear {
                        // Prefetch thumbnails for the next rows when we reach the beginning of a row
                        if gridColumns.count > 0, index % gridColumns.count == 0 {
                            let nextPrefetchCount = gridColumns.count * 2 // prefetch two rows ahead
                            let start = min(index + gridColumns.count, items.count)
                            let end = min(start + nextPrefetchCount, items.count)
                            if start < end {
                                let urls: [URL] = items[start..<end].compactMap { $0.thumbnailUrl }
                                if !urls.isEmpty {
                                    let prefetcher = ImagePrefetcher(urls: urls)
                                    prefetcher.start()
                                }
                            }
                        }

                        // Trigger early load more when reaching a threshold several rows before the end
                        let offset = max(1, gridColumns.count) * preloadRowsAhead
                        let thresholdIndex = max(0, items.count - offset)
                        if index >= thresholdIndex && canLoadMore && !isLoadingMore && !isLoading && appSettings.hasActiveContentFilter {
                            Task { await loadMoreItems() }
                        }
                    }
                }

                if canLoadMore && !isLoadingMore && !items.isEmpty {
                    Color.clear
                        .frame(height: 1)
                        .onAppear {
                            Task { await loadMoreItems() }
                        }
                }

                if isLoadingMore {
                    ProgressView("Lade mehr...")
                        .padding()
                        .gridCellColumns(gridColumns.count)
                }
            }
            .padding(.horizontal, 5)
            .padding(.top, 76) // Angepasst für höhere Bar
            .padding(.bottom)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 4)
                .updating($pullRefreshDistance) { value, state, _ in
                    state = max(0, value.translation.height)
                }
        )
        .refreshable { await performPullToRefresh() }
    }
    
    @ViewBuilder private var pullToRefreshHintOverlay: some View {
        let progress = min(max(pullRefreshDistance / pullRefreshThreshold, 0), 1)
        if pullRefreshDistance > 12 && !isLoading {
            VStack {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 18, weight: .semibold))

                    Text("Zum Aktualisieren ziehen")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
                .scaleEffect(0.92 + progress * 0.08)
                .opacity(Double(progress))
                .padding(.top, 96 + min(pullRefreshDistance * 0.18, 26))

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.snappy(duration: 0.2), value: progress >= 1)
            .allowsHitTesting(false)
        }
    }
    
    @ViewBuilder private var noFilterContentView: some View {
        VStack {
             Spacer()
             Image(systemName: "line.3.horizontal.decrease.circle").font(.largeTitle).foregroundStyle(.secondary).padding(.bottom, 5)
             Text("Keine Inhalte ausgewählt").font(UIConstants.headlineFont)
             Text("Bitte passe deine Filter an, um Inhalte zu sehen.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
             Button("Filter anpassen") { showingFilterSheet = true }.buttonStyle(.bordered).padding(.top)
             Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .refreshable { await performPullToRefresh() }
    }

    // MARK: - Data Loading
    
    @MainActor
    private func performPullToRefresh() async {
        refreshTask?.cancel()
        let task = Task { await refreshItems() }
        refreshTask = task
        await task.value
    }
    
    private func triggerRefreshTask() {
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await refreshItems()
        }
    }

    @MainActor
    private func refreshItems() async {
        guard !isLoading else { return }
        
        errorMessage = nil
        showNoFilterMessage = !appSettings.hasActiveContentFilter
        
        if showNoFilterMessage { return }

        withAnimation(.snappy(duration: 0.24)) {
            isLoading = true
        }
        defer {
            withAnimation(.snappy(duration: 0.24)) {
                isLoading = false
            }
        }

        if authService.isLoggedIn {
            await authService.refreshSeenItemsFromServer()
            guard !Task.isCancelled else { return }
        }

        nextOlderThanIdForApiCall = nil
        canLoadMore = true

        do {
            let result = try await findUnseenItems(startingFrom: nil, excludingItemIDs: [])
            guard !Task.isCancelled else { return }
            
            withAnimation(feedUpdateAnimation) {
                items = result.items
                feedAnimationGeneration += 1
            }
            nextOlderThanIdForApiCall = result.nextOlderThanId
            canLoadMore = !result.apiReachedEnd
            didLoadInitially = true
            
            if !navigationPath.isEmpty { navigationPath = NavigationPath() }
            
        } catch is CancellationError {
            FeedView.logger.info("Refresh task was cancelled.")
        } catch {
            FeedView.logger.error("API fetch failed during refresh: \(error.localizedDescription)")
            errorMessage = "Fehler beim Laden: \(error.localizedDescription)"
            canLoadMore = false
            didLoadInitially = true
        }
    }

    @MainActor
    private func loadMoreItems() async {
        guard !isLoadingMore && canLoadMore && !isLoading && appSettings.hasActiveContentFilter else { return }
        
        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let currentItemIDs = Set(items.map { $0.id })
            let result = try await findUnseenItems(startingFrom: nextOlderThanIdForApiCall, excludingItemIDs: currentItemIDs)
            guard !Task.isCancelled else { return }

            if !result.items.isEmpty {
                withAnimation(feedUpdateAnimation) {
                    items.append(contentsOf: result.items)
                    feedAnimationGeneration += 1
                }
            }
            nextOlderThanIdForApiCall = result.nextOlderThanId
            canLoadMore = !result.apiReachedEnd
            
        } catch is CancellationError {
            FeedView.logger.info("Load more task was cancelled.")
        } catch {
            FeedView.logger.error("API fetch failed during loadMore: \(error.localizedDescription)")
            if items.isEmpty {
                errorMessage = "Fehler beim Nachladen: \(error.localizedDescription)"
            }
            canLoadMore = false
        }
    }
    
    // MARK: - Resume Last Post

    @MainActor
    private func resumeLastPostIfNeeded() async {
        guard !Task.isCancelled, let post = appSettings.postToResume else { return }
        appSettings.postToResume = nil

        let feedType = appSettings.feedType
        guard post.feedType == feedType.rawValue, appSettings.hasActiveContentFilter, navigationPath.isEmpty else { return }

        if let item = items.first(where: { $0.id == post.id }) {
            navigationPath.append(item)
            return
        }

        do {
            let flags = appSettings.apiFlags
            // The API may return items outside the requested flags, so respect the current filter here.
            guard let item = try await apiService.fetchItem(id: post.id, flags: flags), item.flags & flags != 0 else {
                FeedView.logger.info("Last viewed post \(post.id) is unavailable or hidden by the current filter.")
                return
            }
            // Don't interrupt the user if they already moved on while the post was loading.
            guard !Task.isCancelled, navigationPath.isEmpty, appSettings.feedType == feedType else { return }

            resumedItems = [item]
            resumedNextOlderThanId = feedType == .promoted ? item.promoted ?? item.id : item.id
            canLoadMoreResumed = true
            navigationPath.append(ResumedFeedDestination())
            await loadMoreResumedItems()
        } catch {
            FeedView.logger.error("Failed to reopen last viewed post \(post.id): \(error.localizedDescription)")
        }
    }

    @MainActor
    private func loadMoreResumedItems() async {
        guard !isLoadingMoreResumed && canLoadMoreResumed && appSettings.hasActiveContentFilter else { return }
        isLoadingMoreResumed = true
        defer { isLoadingMoreResumed = false }

        // Not bound to the caller's task: opening the detail view can cancel the feed's own task.
        let task = Task {
            try await findUnseenItems(startingFrom: resumedNextOlderThanId, excludingItemIDs: Set(resumedItems.map(\.id)))
        }
        do {
            let result = try await task.value
            resumedItems.append(contentsOf: result.items)
            resumedNextOlderThanId = result.nextOlderThanId
            canLoadMoreResumed = !result.apiReachedEnd
        } catch {
            FeedView.logger.error("Failed to load posts after the reopened post: \(error.localizedDescription)")
        }
    }

    // --- OPTIMIERUNG: Die ausgelagerte, zentrale Ladelogik ---
    private struct FetchResult {
        let items: [Item]
        let nextOlderThanId: Int?
        let apiReachedEnd: Bool
    }
    
    private func findUnseenItems(startingFrom olderThanId: Int?, excludingItemIDs excludedItemIDs: Set<Int>) async throws -> FetchResult {
        var fetchedItems: [Item] = []
        var lastRawItemFromApiResponse: Item?
        var apiSaysNoMoreItems = false
        var currentOlderForLoop: Int? = olderThanId

        if appSettings.hideSeenItems {
            var pagesAttempted = 0
            while fetchedItems.isEmpty && !apiSaysNoMoreItems {
                guard !Task.isCancelled else { throw CancellationError() }
                pagesAttempted += 1
                
                let apiResponse = try await apiService.fetchItems(
                    flags: appSettings.apiFlags,
                    promoted: appSettings.apiPromoted,
                    tags: appSettings.apiExcludedTagsString,
                    olderThanId: currentOlderForLoop,
                    showJunkParameter: appSettings.apiShowJunk
                )

                let rawPageItems = apiResponse.items
                lastRawItemFromApiResponse = rawPageItems.last
                
                let uniqueUnseenItems = rawPageItems.filter { !appSettings.seenItemIDs.contains($0.id) && !excludedItemIDs.contains($0.id) }
                
                fetchedItems.append(contentsOf: uniqueUnseenItems)
                apiSaysNoMoreItems = apiResponse.atEnd == true || (apiResponse.hasOlder == false && apiResponse.hasOlder != nil)
                
                if let lastItem = rawPageItems.last, !apiSaysNoMoreItems {
                    currentOlderForLoop = appSettings.feedType == .promoted ? lastItem.promoted ?? lastItem.id : lastItem.id
                } else if rawPageItems.isEmpty {
                    apiSaysNoMoreItems = true
                }
            }
        } else {
            let apiResponse = try await apiService.fetchItems(
                flags: appSettings.apiFlags,
                promoted: appSettings.apiPromoted,
                tags: appSettings.apiExcludedTagsString,
                olderThanId: olderThanId,
                showJunkParameter: appSettings.apiShowJunk
            )
            fetchedItems = apiResponse.items.filter { !excludedItemIDs.contains($0.id) }
            lastRawItemFromApiResponse = apiResponse.items.last
            apiSaysNoMoreItems = apiResponse.atEnd == true || (apiResponse.hasOlder == false && apiResponse.hasOlder != nil)
        }
        
        let nextIdToUse = appSettings.feedType == .promoted ? lastRawItemFromApiResponse?.promoted ?? lastRawItemFromApiResponse?.id : lastRawItemFromApiResponse?.id
        let finalNextOlderId = nextIdToUse ?? currentOlderForLoop

        return FetchResult(items: fetchedItems, nextOlderThanId: finalNextOlderId, apiReachedEnd: apiSaysNoMoreItems)
    }
}
