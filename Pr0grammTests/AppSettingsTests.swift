import Foundation
import Testing
@testable import Pr0gramm

/// `AppSettings` stores its values in the simulator's user defaults, so the original values are put back.
@MainActor
@Suite("Einstellungen", .serialized)
struct AppSettingsTests {
    private struct Filters {
        let feedType: FeedType
        let sfw, nsfp, nsfw, nsfl, pol: Bool
    }

    private func withSettings(loggedIn: Bool, _ body: (AppSettings) -> Void) {
        let settings = AppSettings()
        let saved = Filters(
            feedType: settings.feedType, sfw: settings.showSFW, nsfp: settings.showNSFP,
            nsfw: settings.showNSFW, nsfl: settings.showNSFL, pol: settings.showPOL
        )
        let savedMode = settings.dataSaverMode
        settings.updateUserLoginStatusForApiFlags(isLoggedIn: loggedIn)
        body(settings)
        settings.feedType = saved.feedType
        settings.showSFW = saved.sfw
        settings.showNSFP = saved.nsfp
        settings.showNSFW = saved.nsfw
        settings.showNSFL = saved.nsfl
        settings.showPOL = saved.pol
        settings.dataSaverMode = savedMode
    }

    private func setFilters(_ settings: AppSettings, sfw: Bool, nsfp: Bool, nsfw: Bool, nsfl: Bool, pol: Bool) {
        settings.showSFW = sfw
        settings.showNSFP = nsfp
        settings.showNSFW = nsfw
        settings.showNSFL = nsfl
        settings.showPOL = pol
    }

    @Test func loggedOutUsersOnlyGetSFW() {
        withSettings(loggedIn: false) { settings in
            settings.feedType = .promoted
            setFilters(settings, sfw: true, nsfp: true, nsfw: true, nsfl: true, pol: true)
            #expect(settings.apiFlags == 1)
        }
    }

    @Test func sfwIncludesNSFPOutsideJunk() {
        withSettings(loggedIn: true) { settings in
            settings.feedType = .promoted
            setFilters(settings, sfw: true, nsfp: false, nsfw: false, nsfl: false, pol: false)
            #expect(settings.apiFlags == 1 | 8)
        }
    }

    @Test func everyFilterHasItsOwnFlagInJunk() {
        withSettings(loggedIn: true) { settings in
            settings.feedType = .junk
            setFilters(settings, sfw: false, nsfp: true, nsfw: false, nsfl: false, pol: false)
            #expect(settings.apiFlags == 8)
            setFilters(settings, sfw: false, nsfp: false, nsfw: true, nsfl: true, pol: true)
            #expect(settings.apiFlags == 2 | 4 | 16)
        }
    }

    @Test func noFilterFallsBackToSFW() {
        withSettings(loggedIn: true) { settings in
            settings.feedType = .new
            setFilters(settings, sfw: false, nsfp: false, nsfw: false, nsfl: false, pol: false)
            #expect(settings.apiFlags == 1)
        }
    }

    @Test func feedTypeDecidesPromotedParameter() {
        withSettings(loggedIn: true) { settings in
            settings.feedType = .new
            #expect(settings.apiPromoted == 0)
            settings.feedType = .promoted
            #expect(settings.apiPromoted == 1)
            settings.feedType = .junk
            #expect(settings.apiPromoted == nil)
            #expect(settings.apiShowJunk)
        }
    }

    @Test func seenItemsAreRememberedOnceAndIgnoreInvalidIDs() {
        // No waiting: the scheduled save would write to the simulator's cache.
        let settings = AppSettings()
        let first = 2_000_000_001, second = 2_000_000_002
        settings.markItemAsSeen(id: first)
        settings.markItemAsSeen(id: first)
        settings.markItemsAsSeen(ids: [first, second, -5])
        settings.markItemAsSeen(id: -1)
        #expect(settings.seenItemIDs.isSuperset(of: [first, second]))
        #expect(!settings.seenItemIDs.contains(-1))
        #expect(!settings.seenItemIDs.contains(-5))
    }

    @Test(arguments: [
        (DataSaverMode.off, false, false), (.off, true, false),
        (.onMeteredNetwork, false, false), (.onMeteredNetwork, true, true),
        (.always, false, true), (.always, true, true)
    ])
    func dataSaverFollowsModeAndNetwork(mode: DataSaverMode, isMetered: Bool, expected: Bool) {
        withSettings(loggedIn: false) { settings in
            settings.dataSaverMode = mode
            settings.isOnMeteredNetwork = isMetered
            #expect(settings.isDataSaverActive == expected)
        }
    }
}

@MainActor
@Suite("Datensparmodus im Player", .serialized)
struct DataSaverPlayerTests {
    @Test func videoLoadsOnlyAfterTheUserStartsIt() throws {
        let settings = AppSettings()
        let savedMode = settings.dataSaverMode
        defer { settings.dataSaverMode = savedMode }
        settings.dataSaverMode = .always

        let item = try JSONDecoder().decode(Item.self, from: Data("""
        {"id":42,"promoted":0,"userId":1,"up":1,"down":0,"created":1,"image":"a.mp4","thumb":"a.jpg",
        "fullsize":"","width":10,"height":10,"audio":false,"flags":1,"user":"test","mark":1}
        """.utf8))
        let manager = VideoPlayerManager()
        manager.configure(settings: settings)

        manager.setupPlayerIfNeeded(for: item, isFullscreen: false)
        #expect(manager.player == nil)
        #expect(manager.itemWaitingForManualStart?.id == 42)

        manager.startWaitingVideo()
        #expect(manager.player != nil)
        #expect(manager.playerItemID == 42)
        #expect(manager.itemWaitingForManualStart == nil)
        manager.cleanupPlayer()
    }
}
