// Pr0gramm/Pr0gramm/Features/Views/Pr0Tok/UnlimitedStyleFeedView+Loading.swift

import SwiftUI
import os
import UIKit

/// Loading of the feed and of post details.
extension UnlimitedStyleFeedView {
    @MainActor
    func refreshItems() async {
        if Task.isCancelled {
            Self.logger.info("RefreshItems (Unlimited) Task was cancelled before execution could begin.")
            return
        }
        
        await MainActor.run {
            if !(self.items.count == 1 && self.items.first?.id == dummyStartItemID) && !self.items.isEmpty {
                self.items = [createDummyStartItem()]
                self.activeItemID = dummyStartItemID
                self.scrolledItemID = dummyStartItemID
                Self.logger.info("RefreshItems: Explicitly set UI to dummy item at the beginning of refresh logic.")
            }
            self.isLoadingFeed = true
            self.errorMessage = nil
            self.canLoadMore = true
            self.isLoadingMore = false
            self.cachedDetails = [:]
            self.infoLoadingStatus = [:]
            self.isProcessingFavoriteGlobal = [:]
        }
        
        let currentApiFlagsForThisRefresh = settings.apiFlags
        let currentFeedTypeForThisRefresh = settings.feedType
        let currentHideSeenForThisRefresh = settings.hideSeenItems
        let currentLoggedInForThisRefresh = authService.isLoggedIn
        let currentlyHasActiveContentFilter = settings.hasActiveContentFilter

        Self.logger.info("RefreshItems (Unlimited) Task started. Attempting with apiFlags: \(currentApiFlagsForThisRefresh)")

        defer {
            Task { @MainActor in
                self.isLoadingFeed = false
                Self.logger.info("RefreshItems (Unlimited) Task finished. isLoadingFeed set to false.")
            }
        }

        if Task.isCancelled { Self.logger.info("RefreshItems (Unlimited) Task was cancelled before guard settings.hasActiveContentFilter."); return }

        guard currentlyHasActiveContentFilter else {
            await MainActor.run {
                self.errorMessage = nil
                self.canLoadMore = false
                self.flagsUsedForLastItemsLoad = currentApiFlagsForThisRefresh
                self.feedTypeUsedForLastLoad = currentFeedTypeForThisRefresh
                self.hideSeenUsedForLastLoad = currentHideSeenForThisRefresh
                self.loggedInUsedForLastLoad = currentLoggedInForThisRefresh
                self.hadActiveContentFilterForLastLoad = currentlyHasActiveContentFilter
            }
            Self.logger.info("Refresh (Unlimited) aborted: No active content filter (apiFlags: \(currentApiFlagsForThisRefresh)). UI shows dummy item.")
            return
        }

        if currentLoggedInForThisRefresh {
            await authService.refreshSeenItemsFromServer()
            guard !Task.isCancelled else { return }
        }
        
        var allFetchedUnseenItems: [Item] = []
        var currentOlderThanIdForRefreshLoop: Int? = nil
        var pagesAttemptedInLoop = 0
        var apiSaysNoMoreItems = false

        do {
            if settings.hideSeenItems {
                while allFetchedUnseenItems.isEmpty && !apiSaysNoMoreItems {
                    if Task.isCancelled { throw CancellationError() }
                    pagesAttemptedInLoop += 1
                    Self.logger.info("RefreshItems: Auto-fetching page \(pagesAttemptedInLoop) for unseen (older: \(currentOlderThanIdForRefreshLoop ?? -1)) with flags \(currentApiFlagsForThisRefresh)")

                    let apiResponse = try await apiService.fetchItems(
                        flags: currentApiFlagsForThisRefresh,
                        promoted: settings.apiPromoted,
                        tags: settings.apiExcludedTagsString,
                        olderThanId: currentOlderThanIdForRefreshLoop,
                        showJunkParameter: settings.apiShowJunk
                    )
                    
                    if Task.isCancelled { throw CancellationError() }

                    var pageItems = apiResponse.items
                    Self.logger.info("API (auto-refresh page \(pagesAttemptedInLoop)) fetched \(pageItems.count) items.")

                    pageItems.removeAll { settings.seenItemIDs.contains($0.id) }
                    Self.logger.info("Filtered \(apiResponse.items.count - pageItems.count) seen items from auto-refresh page \(pagesAttemptedInLoop). \(pageItems.count) unseen remaining.")
                    
                    allFetchedUnseenItems.append(contentsOf: pageItems)
                    
                    if apiResponse.atEnd == true || (apiResponse.hasOlder == false && apiResponse.hasOlder != nil) {
                        apiSaysNoMoreItems = true
                        Self.logger.info("API indicated end of feed during refresh loop (Page \(pagesAttemptedInLoop)).")
                    }
                    
                    if !apiResponse.items.isEmpty && !apiSaysNoMoreItems {
                         currentOlderThanIdForRefreshLoop = settings.feedType == .promoted ? apiResponse.items.last!.promoted ?? apiResponse.items.last!.id : apiResponse.items.last!.id
                    } else if apiResponse.items.isEmpty && !apiSaysNoMoreItems {
                        apiSaysNoMoreItems = true
                        Self.logger.info("API returned 0 items during refresh loop (Page \(pagesAttemptedInLoop)), assuming end.")
                    }
                }
            } else {
                let apiResponse = try await apiService.fetchItems(
                    flags: currentApiFlagsForThisRefresh,
                    promoted: settings.apiPromoted,
                    tags: settings.apiExcludedTagsString,
                    showJunkParameter: settings.apiShowJunk
                )
                allFetchedUnseenItems = apiResponse.items
                if apiResponse.atEnd == true || (apiResponse.hasOlder == false && apiResponse.hasOlder != nil) {
                    apiSaysNoMoreItems = true
                }
                Self.logger.info("API fetch (Unlimited, no hideSeenItems) completed: \(allFetchedUnseenItems.count) items. API at end: \(apiSaysNoMoreItems)")
            }
            
            // Reopen the last viewed post after launch. If it is no longer on the first page,
            // the feed starts at that post instead; refreshing returns to the newest posts.
            var resumedItem: Item?
            if let post = settings.postToResume, post.feedType == currentFeedTypeForThisRefresh.rawValue {
                if let item = allFetchedUnseenItems.first(where: { $0.id == post.id }) {
                    resumedItem = item
                } else if let resumed = await fetchFeedToResume(from: post.id, flags: currentApiFlagsForThisRefresh) {
                    resumedItem = resumed.items.first
                    allFetchedUnseenItems = resumed.items
                    apiSaysNoMoreItems = resumed.reachedEnd
                }
            }

            if Task.isCancelled { Self.logger.info("RefreshItems (Unlimited) Task cancelled after API fetch but before UI update."); return }
            settings.postToResume = nil

            await MainActor.run {
                self.items = [createDummyStartItem()] + allFetchedUnseenItems
                self.errorMessage = nil
                self.canLoadMore = !apiSaysNoMoreItems
                
                if allFetchedUnseenItems.isEmpty {
                    Self.logger.info("Refresh (Unlimited) resulted in 0 new items. canLoadMore set to \(!apiSaysNoMoreItems) based on API signal (\(apiSaysNoMoreItems)).")
                    if self.scrolledItemID != dummyStartItemID { self.scrolledItemID = dummyStartItemID }
                    if self.activeItemID != dummyStartItemID { self.activeItemID = dummyStartItemID }
                } else {
                    Self.logger.info("Refresh (Unlimited) successful. \(allFetchedUnseenItems.count) new items added. scrolledItemID remains on dummy. canLoadMore set to \(!apiSaysNoMoreItems).")
                }
                self.flagsUsedForLastItemsLoad = currentApiFlagsForThisRefresh
                self.feedTypeUsedForLastLoad = currentFeedTypeForThisRefresh
                self.hideSeenUsedForLastLoad = currentHideSeenForThisRefresh
                self.loggedInUsedForLastLoad = currentLoggedInForThisRefresh
                self.hadActiveContentFilterForLastLoad = currentlyHasActiveContentFilter
            }

            if let resumedItem {
                // Let the scroll view appear first, otherwise its scroll handler misses the change.
                try await Task.sleep(for: .milliseconds(100))
                if scrolledItemID == nil || scrolledItemID == dummyStartItemID {
                    scrolledItemID = resumedItem.id
                }
                await loadItemDetailsIfNeeded(for: resumedItem)
            } else if !allFetchedUnseenItems.isEmpty {
                await preloadInitialItems()
            }

        } catch is CancellationError {
            Self.logger.info("RefreshItems (Unlimited) Task API call explicitly cancelled.")
            if items.count <= 1 {
                await MainActor.run { canLoadMore = true }
            }
        } catch {
            Self.logger.error("API fetch (Unlimited) failed during refresh: \(error.localizedDescription)")
            if Task.isCancelled { Self.logger.info("RefreshItems (Unlimited) Task cancelled after API error."); return }
            await MainActor.run {
                self.errorMessage = "Fehler beim Laden: \(error.localizedDescription)"
                self.canLoadMore = false
            }
        }
    }
    
    /// Loads the given post followed by the older posts of the current feed.
    private func fetchFeedToResume(from postID: Int, flags: Int) async -> (items: [Item], reachedEnd: Bool)? {
        do {
            // The API may return items outside the requested flags, so respect the current filter here.
            guard let item = try await apiService.fetchItem(id: postID, flags: flags), item.flags & flags != 0 else { return nil }
            let response = try await apiService.fetchItems(
                flags: flags,
                promoted: settings.apiPromoted,
                tags: settings.apiExcludedTagsString,
                olderThanId: settings.feedType == .promoted ? item.promoted ?? item.id : item.id,
                showJunkParameter: settings.apiShowJunk
            )
            let olderItems = response.items.filter {
                $0.id != item.id && !(settings.hideSeenItems && settings.seenItemIDs.contains($0.id))
            }
            return ([item] + olderItems, response.atEnd == true || response.hasOlder == false)
        } catch {
            Self.logger.error("Failed to reopen last viewed post \(postID): \(error.localizedDescription)")
            return nil
        }
    }

    private func preloadInitialItems() async {
        let firstRealItemIndex = 1
        
        guard items.indices.contains(firstRealItemIndex) else { return }
        
        let initialItem = items[firstRealItemIndex]
        Self.logger.debug("Preloading details for initial active item: \(initialItem.id)")
        await loadItemDetailsIfNeeded(for: initialItem)
        
        let nextIndex = firstRealItemIndex + 1
        if items.indices.contains(nextIndex) && items[nextIndex].id != dummyStartItemID {
            Self.logger.debug("Preloading N+1: Item ID \(items[nextIndex].id)")
            await loadItemDetailsIfNeeded(for: items[nextIndex])
        }
        
        let overNextIndex = firstRealItemIndex + 2
        if items.indices.contains(overNextIndex) && items[overNextIndex].id != dummyStartItemID {
            Self.logger.debug("Preloading N+2: Item ID \(items[overNextIndex].id)")
            await loadItemDetailsIfNeeded(for: items[overNextIndex])
        }
    }
    
    @MainActor
    func loadMoreItems() async {
        guard !isLoadingMore && canLoadMore && !isLoadingFeed else { return }
        
        let lastRealItem = items.last(where: { $0.id != dummyStartItemID })
        
        let olderThanId: Int?
        if settings.feedType == .promoted {
            olderThanId = lastRealItem?.promoted ?? lastRealItem?.id
        } else {
            olderThanId = lastRealItem?.id
        }
        guard let finalOlderThanId = olderThanId else {
            Self.logger.warning("Cannot load more (Unlimited): Could not determine 'older' value from real items.")
            return
        }
        
        isLoadingMore = true
        Self.logger.info("--- Starting loadMoreItems (Unlimited) older than \(finalOlderThanId) ---")
        defer { Task { @MainActor in self.isLoadingMore = false } }

        var itemsToAppend: [Item] = []
        var apiSaysNoMoreItemsAfterLoadMore = false
        var pagesForLoadMore = 0

        do {
            var currentOlderForLoop = finalOlderThanId
            while itemsToAppend.isEmpty && !apiSaysNoMoreItemsAfterLoadMore {
                if Task.isCancelled { throw CancellationError() }
                pagesForLoadMore += 1
                Self.logger.info("LoadMore: Fetching page \(pagesForLoadMore) (older: \(currentOlderForLoop))")

                let apiResponse = try await apiService.fetchItems(
                    flags: settings.apiFlags,
                    promoted: settings.apiPromoted,
                    tags: settings.apiExcludedTagsString,
                    olderThanId: currentOlderForLoop,
                    showJunkParameter: settings.apiShowJunk
                )
                
                if Task.isCancelled { throw CancellationError() }

                var pageItems = apiResponse.items
                let rawPageItemCount = pageItems.count
                
                if settings.hideSeenItems {
                    let originalCount = pageItems.count
                    pageItems.removeAll { settings.seenItemIDs.contains($0.id) }
                    Self.logger.info("LoadMore: Filtered \(originalCount - pageItems.count) seen items. \(pageItems.count) unseen remaining.")
                }
                
                let currentItemIDs = Set(self.items.map { $0.id })
                let uniqueNewPageItems = pageItems.filter { !currentItemIDs.contains($0.id) }
                itemsToAppend.append(contentsOf: uniqueNewPageItems)

                if apiResponse.atEnd == true || (apiResponse.hasOlder == false && apiResponse.hasOlder != nil) {
                    apiSaysNoMoreItemsAfterLoadMore = true
                    Self.logger.info("API indicated end of feed during loadMore loop (Page \(pagesForLoadMore)).")
                }
                
                if rawPageItemCount > 0 && !apiSaysNoMoreItemsAfterLoadMore {
                    if let lastItemInRawPage = apiResponse.items.last {
                        currentOlderForLoop = settings.feedType == .promoted ? lastItemInRawPage.promoted ?? lastItemInRawPage.id : lastItemInRawPage.id
                    } else {
                        apiSaysNoMoreItemsAfterLoadMore = true
                        Self.logger.warning("rawPageItemCount > 0 but apiResponse.items was empty. Assuming end.")
                    }
                } else if rawPageItemCount == 0 && !apiSaysNoMoreItemsAfterLoadMore {
                    apiSaysNoMoreItemsAfterLoadMore = true
                    Self.logger.info("API returned 0 items during loadMore loop (Page \(pagesForLoadMore)), assuming end.")
                }
            }
            
            if Task.isCancelled { Self.logger.info("LoadMoreItems (Unlimited) Task cancelled after API fetch loops."); return }

            if !itemsToAppend.isEmpty {
                self.items.append(contentsOf: itemsToAppend)
                Self.logger.info("LoadMore: Appended \(itemsToAppend.count) new items.")
            }
            
            self.canLoadMore = !apiSaysNoMoreItemsAfterLoadMore
            Self.logger.info("LoadMore (Unlimited) finished. canLoadMore set to \(!apiSaysNoMoreItemsAfterLoadMore) based on API signal (\(apiSaysNoMoreItemsAfterLoadMore)).")
            
            if itemsToAppend.isEmpty && !apiSaysNoMoreItemsAfterLoadMore && settings.hideSeenItems {
                Self.logger.info("LoadMore: No new unseen items found after \(pagesForLoadMore) pages, but API might have more. Will allow further loading attempts.")
            }

        } catch is CancellationError {
            Self.logger.info("LoadMoreItems (Unlimited) Task API call explicitly cancelled.")
        } catch {
            Self.logger.error("API fetch (Unlimited) failed during loadMore: \(error.localizedDescription)")
             if Task.isCancelled { Self.logger.info("LoadMoreItems (Unlimited) Task cancelled after API error."); return }
            if self.items.filter({ $0.id != dummyStartItemID }).isEmpty {
                self.errorMessage = "Fehler beim Nachladen: \(error.localizedDescription)"
            }
            self.canLoadMore = false
        }
    }

    func loadItemDetailsIfNeeded(for item: Item, forceReload: Bool = false) async {
        let itemId = item.id
        if itemId == dummyStartItemID { return }

        if !forceReload && (infoLoadingStatus[itemId] == .loaded || infoLoadingStatus[itemId] == .loading) {
            return
        }
        
        Self.logger.info("Loading details for item \(itemId)... Force reload: \(forceReload)")
        await MainActor.run { infoLoadingStatus[itemId] = .loading }

        do {
            let fetchedInfoResponse = try await apiService.fetchItemInfo(itemId: itemId)
            let sortedTags = fetchedInfoResponse.tags.sorted { $0.confidence > $1.confidence }
            let sortedComments: [ItemComment]
            switch settings.commentSortOrder {
            case .date:
                sortedComments = fetchedInfoResponse.comments.sorted { $0.created < $1.created }
            case .score:
                sortedComments = fetchedInfoResponse.comments.sorted { ($0.up - $0.down) > ($1.up - $1.down) }
            }

            let infoWithSortedTagsAndComments = ItemsInfoResponse(tags: sortedTags, comments: sortedComments)
            
            await MainActor.run {
                cachedDetails[itemId] = infoWithSortedTagsAndComments
                infoLoadingStatus[itemId] = .loaded
            }
            Self.logger.info("Successfully loaded details for item \(itemId). Tags: \(infoWithSortedTagsAndComments.tags.count), Comments: \(infoWithSortedTagsAndComments.comments.count)")
        } catch {
            Self.logger.error("Failed to load details for item \(itemId): \(error.localizedDescription)")
            await MainActor.run { infoLoadingStatus[itemId] = .error(error.localizedDescription) }
        }
    }
    
}
