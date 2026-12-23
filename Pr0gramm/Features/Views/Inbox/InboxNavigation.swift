// Pr0gramm/Pr0gramm/Features/Views/Inbox/InboxNavigation.swift

import SwiftUI

struct ItemNavigationValue: Hashable, Identifiable {
    let item: Item
    let targetCommentID: Int?
    var id: Int { item.id }
}

struct ConversationNavigationValue: Hashable, Identifiable {
    let conversationPartnerName: String
    var id: String { conversationPartnerName }
}

struct ProfileNavigationValue: Hashable, Identifiable {
    let username: String
    var id: String { username }
}

enum InboxViewMessageType: Int, CaseIterable, Identifiable {
    case comments = 1
    case stelzes = 4
    case notifications = 2
    case privateMessages = 3

    var id: Int { rawValue }

    var baseDisplayName: String {
        switch self {
        case .comments: "Kommentare"
        case .stelzes: "Stelzes"
        case .notifications: "System"
        case .privateMessages: "Privat"
        }
    }

    var systemImage: String {
        switch self {
        case .comments: "text.bubble"
        case .stelzes: "person.2"
        case .notifications: "bell"
        case .privateMessages: "envelope"
        }
    }

    var emptyTitle: String {
        switch self {
        case .comments: "Keine Kommentare"
        case .stelzes: "Keine neuen Posts"
        case .notifications: "Keine Systemnachrichten"
        case .privateMessages: "Keine privaten Nachrichten"
        }
    }

    var emptyDescription: String {
        switch self {
        case .comments: "Antworten auf deine Posts und Kommentare erscheinen hier."
        case .stelzes: "Hier erscheinen Posts von Nutzern, denen du folgst, wenn sie zu deinen Filtern passen."
        case .notifications: "Hier meldet sich pr0gramm bei dir."
        case .privateMessages: "Deine Unterhaltungen mit anderen Nutzern erscheinen hier."
        }
    }

    func unreadCount(in counts: InboxUnreadCounts) -> Int {
        switch self {
        case .comments: counts.comments + counts.mentions
        case .stelzes: counts.follows
        case .notifications: counts.notifications
        case .privateMessages: counts.privateMessages
        }
    }
}

/// Groups inbox messages into sections by age.
enum InboxDateSection: Int, CaseIterable, Identifiable {
    case today, yesterday, thisWeek, older

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .today: "Heute"
        case .yesterday: "Gestern"
        case .thisWeek: "Letzte 7 Tage"
        case .older: "Älter"
        }
    }

    init(timestamp: Int, now: Date = Date(), calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(timestamp)))
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        switch days {
        case ...0: self = .today
        case 1: self = .yesterday
        case 2..<7: self = .thisWeek
        default: self = .older
        }
    }

    static func grouped(
        _ messages: [InboxMessage],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [(section: InboxDateSection, messages: [InboxMessage])] {
        let groups = Dictionary(grouping: messages) {
            InboxDateSection(timestamp: $0.created, now: now, calendar: calendar)
        }
        return allCases.compactMap { section in
            groups[section].map { (section, $0) }
        }
    }
}
