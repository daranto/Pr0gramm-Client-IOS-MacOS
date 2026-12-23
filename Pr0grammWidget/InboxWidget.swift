import SwiftUI
import WidgetKit

struct InboxWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSharedState.inboxWidgetKind, provider: InboxProvider()) { entry in
            InboxWidgetView(entry: entry)
                .widgetURL(WidgetLink.inbox)
        }
        .configurationDisplayName("Nachrichten")
        .description("Zeigt, wie viele ungelesene Nachrichten du hast.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct InboxEntry: TimelineEntry {
    let date: Date
    let unread: WidgetSharedState.Unread?
}

/// The app reloads this widget whenever the count changes, so the timeline never expires on its own.
struct InboxProvider: TimelineProvider {
    func placeholder(in context: Context) -> InboxEntry {
        InboxEntry(date: .now, unread: .init(count: 3, date: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (InboxEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<InboxEntry>) -> Void) {
        completion(Timeline(entries: [currentEntry], policy: .never))
    }

    private var currentEntry: InboxEntry { InboxEntry(date: .now, unread: WidgetSharedState.unread()) }
}

struct InboxWidgetView: View {
    let entry: InboxEntry
    @Environment(\.widgetFamily) private var family

    private var count: Int { entry.unread?.count ?? 0 }

    private var summary: String {
        guard entry.unread != nil else { return "Nicht angemeldet" }
        return switch count {
        case 0: "Alles gelesen"
        case 1: "1 neue Nachricht"
        default: "\(count) neue Nachrichten"
        }
    }

    private var symbol: String { count > 0 ? "envelope.badge.fill" : "envelope.open.fill" }

    var body: some View {
        content
            .containerBackground(.background, for: .widget)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("pr0gramm: \(summary)")
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            Label(summary, systemImage: symbol)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol)
                        .font(.caption)
                    Text(entry.unread == nil ? "–" : "\(count)")
                        .font(.title2.weight(.semibold))
                        .minimumScaleFactor(0.6)
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label("pr0gramm", systemImage: symbol)
                    .font(.headline)
                Text(summary)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(.orange)
                Spacer()
                if entry.unread != nil {
                    Text("\(count)")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .contentTransition(.numericText())
                }
                Text(summary)
                    .font(.subheadline.weight(.medium))
                    .minimumScaleFactor(0.8)
                if let date = entry.unread?.date {
                    // The count is only as fresh as the last time the app could check.
                    Text("Stand \(date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "de_DE"))))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
