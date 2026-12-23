// Pr0gramm/Pr0gramm/Shared/WidgetSharedState.swift
// Belongs to the app and to the widget extension.

import Foundation
import WidgetKit

/// What the app tells its widgets through the shared app group.
enum WidgetSharedState {
    static let appGroup = "group.com.aetherium.Pr0gramm.shared"
    static let inboxWidgetKind = "InboxWidget"
    static let popularPostsWidgetKind = "PopularPostsWidget"

    private static let unreadCountKey = "unreadCount_v1"
    private static let unreadCountDateKey = "unreadCountDate_v1"

    struct Unread: Equatable {
        let count: Int
        let date: Date
    }

    /// Nil while nobody is logged in.
    static func unread(in defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) -> Unread? {
        guard let defaults,
              let count = defaults.object(forKey: unreadCountKey) as? Int,
              let date = defaults.object(forKey: unreadCountDateKey) as? Date else { return nil }
        return Unread(count: count, date: date)
    }

    static func setUnreadCount(
        _ count: Int?,
        now: Date = Date(),
        in defaults: UserDefaults? = UserDefaults(suiteName: appGroup)
    ) {
        guard let defaults else { return }
        let previousCount = defaults.object(forKey: unreadCountKey) as? Int
        if let count {
            defaults.set(count, forKey: unreadCountKey)
            defaults.set(now, forKey: unreadCountDateKey)
        } else {
            defaults.removeObject(forKey: unreadCountKey)
            defaults.removeObject(forKey: unreadCountDateKey)
        }
        // The system limits how often widgets may reload.
        if previousCount != count {
            WidgetCenter.shared.reloadTimelines(ofKind: inboxWidgetKind)
        }
    }
}

/// Links the widgets open in the app.
enum WidgetLink {
    static let inbox = URL(string: "pr0grammapp://inbox")!

    static func item(_ id: Int) -> URL { URL(string: "pr0grammapp://item/\(id)")! }
}
