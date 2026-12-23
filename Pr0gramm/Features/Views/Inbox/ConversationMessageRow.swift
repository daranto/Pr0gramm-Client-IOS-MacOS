// Pr0gramm/Pr0gramm/Features/Views/Inbox/ConversationMessageRow.swift

import SwiftUI
import Kingfisher

/// Where a message sits in the conversation. Messages sent shortly after each other by the
/// same person form a group that shares one avatar and one time.
struct ConversationMessageLayout: Identifiable, Equatable {
    let message: PrivateMessage
    let startsGroup: Bool
    let endsGroup: Bool
    /// Set on the first message of a day.
    let dayTitle: String?

    var id: Int { message.id }
    var isSentByCurrentUser: Bool { message.sent == 1 }

    private static let maxGap = 5 * 60

    /// Expects the messages from oldest to newest.
    static func make(
        for messages: [PrivateMessage],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ConversationMessageLayout] {
        func date(_ message: PrivateMessage) -> Date { Date(timeIntervalSince1970: TimeInterval(message.created)) }
        func belongTogether(_ first: PrivateMessage, _ second: PrivateMessage) -> Bool {
            first.sent == second.sent
                && second.created - first.created <= maxGap
                && calendar.isDate(date(first), inSameDayAs: date(second))
        }

        return messages.indices.map { index in
            let message = messages[index]
            let previous = index > messages.startIndex ? messages[index - 1] : nil
            let next = index + 1 < messages.endIndex ? messages[index + 1] : nil
            let isNewDay = previous.map { !calendar.isDate(date($0), inSameDayAs: date(message)) } ?? true
            return ConversationMessageLayout(
                message: message,
                startsGroup: previous.map { !belongTogether($0, message) } ?? true,
                endsGroup: next.map { !belongTogether(message, $0) } ?? true,
                dayTitle: isNewDay ? dayTitle(for: date(message), now: now, calendar: calendar) : nil
            )
        }
    }

    static func dayTitle(for date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Heute" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "Gestern" }

        var style = Date.FormatStyle(locale: Locale(identifier: "de_DE"), calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.wide)
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            style = style.weekday(.wide)
        } else {
            style = style.year()
        }
        return date.formatted(style)
    }
}

struct ConversationMessageRow: View {
    let entry: ConversationMessageLayout
    let partnerName: String
    let delivery: ConversationModel.Delivery?
    let linkedPost: ConversationModel.LinkedPost?
    let onOpenPost: (ConversationMessageContent.PostLink) -> Void
    let onRetry: () -> Void
    let onDiscard: () -> Void

    private let content: ConversationMessageContent

    init(
        entry: ConversationMessageLayout,
        partnerName: String,
        delivery: ConversationModel.Delivery?,
        linkedPost: (Int) -> ConversationModel.LinkedPost?,
        onOpenPost: @escaping (ConversationMessageContent.PostLink) -> Void,
        onRetry: @escaping () -> Void,
        onDiscard: @escaping () -> Void
    ) {
        self.entry = entry
        self.partnerName = partnerName
        self.delivery = delivery
        self.onOpenPost = onOpenPost
        self.onRetry = onRetry
        self.onDiscard = onDiscard
        content = ConversationMessageContent(entry.message.message ?? "")
        self.linkedPost = content.postLink.flatMap { linkedPost($0.itemID) }
    }

    private var isSent: Bool { entry.isSentByCurrentUser }
    private var alignment: HorizontalAlignment { isSent ? .trailing : .leading }

    private var time: String {
        Date(timeIntervalSince1970: TimeInterval(entry.message.created))
            .formatted(.dateTime.hour().minute().locale(Locale(identifier: "de_DE")))
    }

    var body: some View {
        VStack(alignment: alignment, spacing: 4) {
            VStack(alignment: alignment, spacing: 4) {
                if let link = content.postLink {
                    ConversationPostCard(link: link, post: linkedPost) { onOpenPost(link) }
                }
                if let text = content.text {
                    if content.isEmojiOnly {
                        Text(text)
                            .font(.system(size: 44))
                            .padding(.vertical, 2)
                    } else {
                        bubble(text)
                    }
                }
            }
            .contentShape(.contextMenuPreview, .rect(cornerRadius: 20))
            .contextMenu {
                Button("Kopieren", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = entry.message.message
                }
                if case .failed = delivery {
                    Button("Erneut senden", systemImage: "arrow.clockwise", action: onRetry)
                    Button("Verwerfen", systemImage: "trash", role: .destructive, action: onDiscard)
                }
            }
            footer
        }
        .opacity(delivery == .sending ? 0.6 : 1)
        .padding(isSent ? .leading : .trailing, 52)
        .frame(maxWidth: .infinity, alignment: isSent ? .trailing : .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(isSent ? "Du" : partnerName), \(time)")
    }

    // MARK: - Bubble

    private func bubble(_ text: String) -> some View {
        Text(attributed(text))
            .userMentionNavigation()
            .font(.body)
            .foregroundStyle(isSent ? .white : .primary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                isSent ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color(uiColor: .secondarySystemBackground)),
                in: bubbleShape
            )
    }

    private func attributed(_ text: String) -> AttributedString {
        var result = MessageTextFormatter.attributedString(for: text)
        for run in result.runs where run.link != nil {
            result[run.range].foregroundColor = isSent ? .white : .accentColor
            result[run.range].underlineStyle = .single
        }
        return result
    }

    /// Bubbles of one group sit close together, so the corners between them are tighter.
    /// The last one points to its sender with a small corner.
    private var bubbleShape: UnevenRoundedRectangle {
        let round: CGFloat = 20
        let tight: CGFloat = 6
        let top = entry.startsGroup && content.postLink == nil ? round : tight
        return UnevenRoundedRectangle(
            topLeadingRadius: isSent ? round : top,
            bottomLeadingRadius: isSent ? round : tight,
            bottomTrailingRadius: isSent ? tight : round,
            topTrailingRadius: isSent ? top : round,
            style: .continuous
        )
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        switch delivery {
        case .sending:
            footerText("Wird gesendet …")
        case .failed(let reason):
            Button(action: onRetry) {
                Label("Nicht gesendet. Erneut versuchen", systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(reason)
        case nil:
            if entry.endsGroup { footerText(time) }
        }
    }

    private func footerText(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }
}

/// Preview of a pr0gramm post that was linked in a message.
struct ConversationPostCard: View {
    let link: ConversationMessageContent.PostLink
    let post: ConversationModel.LinkedPost?
    let onOpen: () -> Void

    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 72

    private var title: String {
        if case .loaded(let item) = post { return item.user }
        return "Post \(link.itemID)"
    }

    private var subtitle: String {
        switch post {
        case .loaded(let item): "\(item.up - item.down) Benis"
        case .filtered: "Von deinen Filtern ausgeblendet"
        case .unavailable: "Vorschau nicht verfügbar"
        case .loading, nil: "Wird geladen …"
        }
    }

    private var kind: (text: String, symbol: String) {
        if link.commentID != nil { return ("Kommentar", "text.bubble.fill") }
        if case .loaded(let item) = post { return item.isVideo ? ("Video", "play.fill") : ("Bild", "photo.fill") }
        return ("pr0gramm", "link")
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                thumbnail
                VStack(alignment: .leading, spacing: 3) {
                    Label(kind.text, systemImage: kind.symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .padding(.trailing, 6)
            .frame(maxWidth: 300)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(kind.text), \(title), \(subtitle)")
        .accessibilityHint("Öffnet den Post")
    }

    private var thumbnail: some View {
        Color(uiColor: .tertiarySystemFill)
            .overlay {
                if case .loaded(let item) = post {
                    KFImage(item.thumbnailUrl)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else if case .filtered = post {
                    Image(systemName: "eye.slash.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: thumbnailSize, height: thumbnailSize)
            .clipShape(.rect(cornerRadius: 13))
    }
}
