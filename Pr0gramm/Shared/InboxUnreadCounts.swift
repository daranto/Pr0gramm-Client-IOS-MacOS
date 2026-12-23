// Pr0gramm/Pr0gramm/Shared/InboxUnreadCounts.swift

import Foundation

/// The unread counters the server reports with every user sync.
struct InboxUnreadCounts: Equatable, Sendable {
    var comments = 0
    var mentions = 0
    var privateMessages = 0
    var notifications = 0
    var follows = 0

    static let none = InboxUnreadCounts()

    var total: Int { comments + mentions + privateMessages + notifications + follows }

    init() {}

    init(_ counts: InboxCounts?) {
        comments = max(0, counts?.comments ?? 0)
        mentions = max(0, counts?.mentions ?? 0)
        privateMessages = max(0, counts?.messages ?? 0)
        notifications = max(0, counts?.notifications ?? 0)
        follows = max(0, counts?.follows ?? 0)
    }
}

/// Message kinds as `/inbox/read` expects them.
enum InboxReadType: String, Sendable {
    case comment
    case message
    case notification
    case follows

    /// The inbox endpoints return both "follow" and "follows" for the same kind.
    init?(messageType: String?) {
        switch messageType?.lowercased() {
        case "comment": self = .comment
        case "message": self = .message
        case "notification": self = .notification
        case "follow", "follows": self = .follows
        default: return nil
        }
    }
}

struct InboxReadReceipt: Hashable, Sendable {
    let type: InboxReadType
    let messageID: Int
}
