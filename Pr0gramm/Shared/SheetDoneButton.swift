// Pr0gramm/Pr0gramm/Shared/SheetDoneButton.swift

import SwiftUI

/// The button that closes a sheet. Every sheet uses it, so that it looks the same everywhere.
/// Only sheets that discard input use "Abbrechen" instead.
struct SheetDoneButton: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Fertig", action: action)
        }
    }
}
