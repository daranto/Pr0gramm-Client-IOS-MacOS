// Pr0gramm/Pr0gramm/Features/Views/Inbox/InboxRows.swift

import SwiftUI
import Kingfisher

/// Round avatar with the user's initials in their rank color. pr0gramm has no profile pictures.
struct InboxAvatar: View {
    let name: String
    let mark: Int
    @ScaledMetric private var size: CGFloat

    init(name: String, mark: Int, size: CGFloat = 48) {
        self.name = name
        self.mark = mark
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        let rank = Mark(rawValue: mark)
        Circle()
            .fill(rank.displayColor.gradient)
            // White and very dark ranks would vanish on a background of the same brightness.
            .overlay { Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5) }
            .overlay {
                Text(Self.initials(of: name))
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(rank.hasLightColor ? Color.black.opacity(0.75) : .white)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    static func initials(of name: String) -> String {
        let initials = name.filter { $0.isLetter || $0.isNumber }.prefix(2).uppercased()
        return initials.isEmpty ? "?" : initials
    }
}

/// Small colored dot for the user's rank.
struct InboxMarkDot: View {
    let mark: Int

    var body: some View {
        Circle()
            .fill(Mark(rawValue: mark).displayColor)
            .overlay { Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.5) }
            .frame(width: 9, height: 9)
            .accessibilityHidden(true)
    }
}

enum InboxDateText {
    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.unitsStyle = .short
        return formatter
    }()

    static func relative(_ timestamp: Int, now: Date = Date()) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        guard now.timeIntervalSince(date) >= 60 else { return "gerade eben" }
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// Compact point in time as in chat lists: "20:25", "Gestern", "Montag" or "01.12.26".
    static func stamp(_ timestamp: Int, now: Date = Date(), calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let style = Date.FormatStyle(locale: Locale(identifier: "de_DE"), calendar: calendar, timeZone: calendar.timeZone)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return switch days {
        case ...0: date.formatted(style.hour().minute())
        case 1: "Gestern"
        case 2..<7: date.formatted(style.weekday(.wide))
        default: date.formatted(style.day(.twoDigits).month(.twoDigits).year(.twoDigits))
        }
    }
}

struct InboxConversationRow: View {
    let conversation: InboxConversation

    private var isUnread: Bool { conversation.unreadCount > 0 }

    private var subtitle: String {
        if conversation.blocked != 0 { return "Blockiert" }
        if conversation.canReceiveMessages == 0 { return "Empfängt keine Nachrichten" }
        return switch conversation.unreadCount {
        case ...0: Mark(rawValue: conversation.mark).displayName
        case 1: "1 neue Nachricht"
        default: "\(conversation.unreadCount) neue Nachrichten"
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            InboxAvatar(name: conversation.name, mark: conversation.mark, size: 54)
                .opacity(conversation.blocked != 0 ? 0.5 : 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(conversation.name)
                    .font(.body.weight(isUnread ? .bold : .semibold))
                Text(subtitle)
                    .font(.subheadline.weight(isUnread ? .medium : .regular))
                    .foregroundStyle(isUnread ? .primary : .secondary)
            }
            .lineLimit(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 6) {
                Text(InboxDateText.stamp(conversation.lastMessage))
                    .font(.footnote)
                    .foregroundStyle(isUnread ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                if isUnread {
                    InboxCountBadge(count: conversation.unreadCount)
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(conversation.name), \(subtitle), \(InboxDateText.stamp(conversation.lastMessage))")
    }
}

struct InboxMessageRow: View {
    let message: InboxMessage

    private var type: InboxReadType? { InboxReadType(messageType: message.type) }
    private var isUnread: Bool { message.read == 0 }

    private var titleText: String {
        switch type {
        case .comment: message.name ?? "Kommentar"
        case .notification: "pr0gramm"
        case .message: message.name ?? "Nachricht"
        case .follows: message.name ?? "Unbekannter Nutzer"
        case nil: "Unbekannte Nachricht"
        }
    }

    private var symbolName: String {
        switch type {
        case .comment: "arrowshape.turn.up.left.fill"
        case .follows: "photo.fill"
        case .message: "envelope.fill"
        case .notification, nil: "bell.fill"
        }
    }

    private var showsMark: Bool { type != .notification && type != nil }

    private var attributedMessageContent: AttributedString? {
        guard type != .follows, let text = message.message, !text.isEmpty else { return nil }
        var result = MessageTextFormatter.attributedString(for: text)
        for run in result.runs where run.link != nil {
            result[run.range].foregroundColor = .accentColor
        }
        return result
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            leadingImage

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if showsMark {
                        InboxMarkDot(mark: message.mark ?? -1)
                    }
                    Text(titleText)
                        .font(.subheadline.weight(isUnread ? .bold : .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(InboxDateText.relative(message.created))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .layoutPriority(1)
                    if isUnread {
                        Circle()
                            .fill(.tint)
                            .frame(width: 9, height: 9)
                            .accessibilityLabel("Ungelesen")
                    }
                }

                if let content = attributedMessageContent {
                    Text(content)
                        .userMentionNavigation()
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(type == .notification ? 3 : 8)
                        .fixedSize(horizontal: false, vertical: true)
                } else if type == .follows {
                    Text("hat einen neuen Post hochgeladen")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if type == .comment, let score = message.score, score != 0 {
                    Label("\(score)", systemImage: score > 0 ? "plus.circle" : "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(score) Benis")
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var leadingImage: some View {
        if (type == .comment || type == .follows), let url = message.itemThumbnailUrl {
            KFImage(url)
                .resizable()
                .placeholder { Color.secondary.opacity(0.15) }
                .aspectRatio(contentMode: .fill)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: symbolName)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(.tint, in: .circle)
                        .overlay { Circle().strokeBorder(Color(uiColor: .systemBackground), lineWidth: 2) }
                        .offset(x: 6, y: 6)
                }
                .padding(.trailing, 2)
                .accessibilityHidden(true)
        } else {
            Image(systemName: symbolName)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 56, height: 56)
                .background(.tint.opacity(0.14), in: .rect(cornerRadius: 12))
                .padding(.trailing, 2)
                .accessibilityHidden(true)
        }
    }
}

struct SystemNotificationDetailView: View {
    let message: InboxMessage

    private var formattedDate: String {
        Date(timeIntervalSince1970: TimeInterval(message.created))
            .formatted(date: .abbreviated, time: .shortened)
    }

    private var attributedMessageContent: AttributedString {
        let trimmed = message.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var result = MessageTextFormatter.attributedString(for: trimmed.isEmpty ? "Keine Nachricht vorhanden." : trimmed)
        for run in result.runs where run.link != nil {
            result[run.range].foregroundColor = .accentColor
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "bell.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 48, height: 48)
                        .background(.tint.opacity(0.14), in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Systemnachricht")
                            .font(.headline)
                        Text(formattedDate)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(attributedMessageContent)
                    .userMentionNavigation()
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle("System")
        .navigationBarTitleDisplayMode(.inline)
    }
}
