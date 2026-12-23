import SwiftUI

/// Manages the currently selected main tab and handles navigation requests between different parts of the app.
@Observable
@MainActor // Ensure all updates to published properties happen on the main thread
final class NavigationService {

    /// The currently active main tab (e.g., Feed, Search). Views observe this to switch content.
    var selectedTab: Tab = .feed {
        willSet {
            print("🔔 NavigationService.selectedTab WILL CHANGE from \(selectedTab) to \(newValue)")
        }
        didSet {
            print("🔔 NavigationService.selectedTab DID CHANGE to \(selectedTab) (was: \(oldValue))")
        }
    }

    /// Holds a tag string requested for search, typically set when a tag is tapped in the detail view.
    /// The `SearchView` observes this property to automatically initiate a search when the tag is set and the Search tab becomes active.
    var pendingSearchTag: String? = nil

    /// Set when a widget asks for the inbox. `ProfileView` opens it and resets the flag.
    var isInboxRequested = false

    func requestInbox() {
        isInboxRequested = true
        selectedTab = .profile
    }

    /// Call this method to switch to the Search tab and initiate a search for the given tag.
    /// - Parameter tag: The tag string to search for.
    func requestSearch(tag: String) {
        print("NavigationService: Requesting search for tag '\(tag)' and switching to Search tab.")
        // Set the tag *before* switching the tab. This ensures SearchView
        // sees the tag when its `onAppear` or `onChange` is triggered.
        self.pendingSearchTag = tag
        // Switch the active tab to Search.
        self.selectedTab = .search
    }
}
