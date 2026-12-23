import Foundation
import Testing
@testable import Pr0gramm

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

private func timestamp(_ day: Int, _ hour: Int, _ minute: Int = 0, year: Int = 2026, month: Int = 12) -> Int {
    Int(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!.timeIntervalSince1970)
}

private let now = Date(timeIntervalSince1970: TimeInterval(timestamp(23, 12)))

@Suite("Nachrichtenliste nach Datum")
struct InboxDateSectionTests {
    @Test func usesCalendarDaysInsteadOf24Hours() {
        func section(_ timestamp: Int) -> InboxDateSection {
            InboxDateSection(timestamp: timestamp, now: now, calendar: calendar)
        }
        #expect(section(timestamp(23, 0, 1)) == .today)
        #expect(section(timestamp(22, 23, 59)) == .yesterday)
        #expect(section(timestamp(17, 8)) == .thisWeek)
        #expect(section(timestamp(16, 8)) == .older)
        // A server clock that runs ahead must not hide a message.
        #expect(section(timestamp(24, 1)) == .today)
    }
}

@Suite("Zeitangabe in der Übersicht")
struct InboxDateStampTests {
    @Test func getsCoarserWithAge() {
        func stamp(_ timestamp: Int) -> String {
            InboxDateText.stamp(timestamp, now: now, calendar: calendar)
        }
        #expect(stamp(timestamp(23, 8, 5)) == "08:05")
        #expect(stamp(timestamp(22, 23, 59)) == "Gestern")
        #expect(stamp(timestamp(21, 9)) == "Montag")
        #expect(stamp(timestamp(1, 9)) == "01.12.26")
    }
}

@Suite("Aufbau einer Unterhaltung")
struct ConversationMessageLayoutTests {
    private func message(_ id: Int, _ created: Int, sent: Bool) -> PrivateMessage {
        PrivateMessage(id: id, created: created, mark: 1, message: "Hallo", name: "anna", read: 1, sent: sent ? 1 : 0)
    }

    @Test func groupsQuickMessagesOfTheSamePerson() {
        let layout = ConversationMessageLayout.make(for: [
            message(1, timestamp(23, 10, 0), sent: false),
            message(2, timestamp(23, 10, 3), sent: false),
            message(3, timestamp(23, 10, 4), sent: true),
            message(4, timestamp(23, 10, 30), sent: true)
        ], now: now, calendar: calendar)
        #expect(layout.map(\.startsGroup) == [true, false, true, true])
        #expect(layout.map(\.endsGroup) == [false, true, true, true])
    }

    @Test func showsEveryDayOnce() {
        let layout = ConversationMessageLayout.make(for: [
            message(1, timestamp(24, 9, year: 2025), sent: false),
            message(2, timestamp(1, 9), sent: false),
            message(3, timestamp(22, 23, 59), sent: false),
            message(4, timestamp(23, 0, 1), sent: false),
            message(5, timestamp(23, 0, 2), sent: false)
        ], now: now, calendar: calendar)
        #expect(layout.map(\.dayTitle) == ["24. Dezember 2025", "Dienstag, 1. Dezember", "Gestern", "Heute", nil])
        // Midnight separates messages that are only two minutes apart.
        #expect(layout[2].endsGroup && layout[3].startsGroup)
    }
}

@Suite("Links")
struct LinkParserTests {
    @Test(arguments: [
        ("https://pr0gramm.com/top/12345", 12345, nil),
        ("https://pr0gramm.com/new/12345:comment678", 12345, 678),
        ("https://pr0gramm.com/12345", 12345, nil)
    ] as [(String, Int, Int?)])
    func findsPostAndComment(link: String, itemID: Int, commentID: Int?) throws {
        let result = try #require(Pr0grammLinkParser.parse(url: URL(string: link)!))
        #expect(result.itemID == itemID)
        #expect(result.commentID == commentID)
    }

    @Test func ignoresOtherSites() {
        #expect(Pr0grammLinkParser.parse(url: URL(string: "https://example.com/top/12345")!) == nil)
    }
}

@Suite("Gemeinsame Daten mit dem Widget")
struct WidgetSharedStateTests {
    @Test func storesAndRemovesTheUnreadCount() throws {
        let name = "WidgetSharedStateTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(WidgetSharedState.unread(in: defaults) == nil)
        WidgetSharedState.setUnreadCount(3, now: now, in: defaults)
        #expect(WidgetSharedState.unread(in: defaults) == .init(count: 3, date: now))
        WidgetSharedState.setUnreadCount(nil, in: defaults)
        #expect(WidgetSharedState.unread(in: defaults) == nil)
    }
}
