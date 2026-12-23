// Pr0gramm/Pr0gramm/Features/Views/Inbox/ConversationMessageContent.swift

import Foundation

/// What a private message shows: its text, a linked post, or just large emojis.
struct ConversationMessageContent: Equatable {
    struct PostLink: Hashable {
        let itemID: Int
        let commentID: Int?
    }

    /// Nil when the message consists of nothing but the post link.
    let text: String?
    let postLink: PostLink?
    let isEmojiOnly: Bool

    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let maxLargeEmojis = 4

    init(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(location: 0, length: trimmed.utf16.count)
        var link: PostLink?
        var isOnlyLink = false

        for match in Self.linkDetector.matches(in: trimmed, range: range) {
            guard let url = match.url, let target = Pr0grammLinkParser.parse(url: url) else { continue }
            link = PostLink(itemID: target.itemID, commentID: target.commentID)
            isOnlyLink = NSEqualRanges(match.range, range)
            break
        }

        postLink = link
        text = isOnlyLink ? nil : trimmed
        isEmojiOnly = Self.isEmojiOnly(trimmed)
    }

    private static func isEmojiOnly(_ text: String) -> Bool {
        let characters = text.filter { !$0.isWhitespace }
        return (1...maxLargeEmojis).contains(characters.count) && characters.allSatisfy(\.isEmoji)
    }
}

private extension Character {
    var isEmoji: Bool {
        guard let first = unicodeScalars.first else { return false }
        // Digits count as emoji scalars too, but only become one together with further scalars.
        return first.properties.isEmojiPresentation || (first.properties.isEmoji && unicodeScalars.count > 1)
    }
}
