// Pr0gramm/Pr0gramm/Shared/DataSaverMode.swift

import Foundation

/// When the app holds back videos and preloading to save data.
enum DataSaverMode: Int, CaseIterable, Identifiable {
    case off = 0
    case onMeteredNetwork = 1
    case always = 2

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .off: "Aus"
        case .onMeteredNetwork: "Bei mobilen Daten"
        case .always: "Immer"
        }
    }

    func isActive(onMeteredNetwork isMetered: Bool) -> Bool {
        switch self {
        case .off: false
        case .onMeteredNetwork: isMetered
        case .always: true
        }
    }
}
