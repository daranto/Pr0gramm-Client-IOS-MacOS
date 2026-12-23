// Pr0gramm/Pr0gramm/Shared/AccessibilityLabels.swift

import SwiftUI

extension View {
    /// Describes a vote button. Without a label, VoiceOver reads the symbols as "Remove" and "Add".
    func voteAccessibility(_ label: String, isActive: Bool) -> some View {
        accessibilityLabel(label)
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// Describes a post in a thumbnail grid.
    func thumbnailAccessibility(for item: Item, isSeen: Bool) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(item.thumbnailAccessibilityLabel(isSeen: isSeen))
    }
}

extension Item {
    func thumbnailAccessibilityLabel(isSeen: Bool) -> String {
        var parts = ["\(isVideo ? "Video" : "Bild") von \(user)", "\(up - down) Benis"]
        if isPinned { parts.append("angepinnt") }
        if isSeen { parts.append("gesehen") }
        return parts.joined(separator: ", ")
    }
}
