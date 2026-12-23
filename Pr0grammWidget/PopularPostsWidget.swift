import SwiftUI
import WidgetKit

struct PopularPostsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSharedState.popularPostsWidgetKind, provider: PopularPostsProvider()) { entry in
            PopularPostsWidgetView(entry: entry)
        }
        .configurationDisplayName("Beliebt")
        .description("Die neuesten beliebten Posts. Zeigt ausschließlich SFW-Inhalte.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct PopularPostsEntry: TimelineEntry {
    struct Post: Identifiable {
        let id: Int
        let thumbnail: UIImage?
    }

    let date: Date
    let posts: [Post]

    static let placeholder = PopularPostsEntry(date: .now, posts: (0..<16).map { Post(id: $0, thumbnail: nil) })
}

struct PopularPostsProvider: TimelineProvider {
    func placeholder(in context: Context) -> PopularPostsEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (PopularPostsEntry) -> Void) {
        let count = PopularPostsGrid(family: context.family).count
        Task { completion(await PopularPostsLoader.load(count: count) ?? .placeholder) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PopularPostsEntry>) -> Void) {
        let count = PopularPostsGrid(family: context.family).count
        Task {
            if let entry = await PopularPostsLoader.load(count: count) {
                completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
            } else {
                // Offline: try again soon.
                completion(Timeline(
                    entries: [PopularPostsEntry(date: .now, posts: [])],
                    policy: .after(.now.addingTimeInterval(5 * 60))
                ))
            }
        }
    }
}

enum PopularPostsLoader {
    private struct Response: Decodable {
        struct Item: Decodable {
            let id: Int
            let promoted: Int
            let thumb: String
            let flags: Int
        }
        let items: [Item]
    }

    private static let sfwFlag = 1

    static func load(count: Int) async -> PopularPostsEntry? {
        // The widget is visible to everybody near the phone, so it requests SFW posts only,
        // whatever filters are active in the app.
        let url = URL(string: "https://pr0gramm.com/api/items/get?flags=\(sfwFlag)&promoted=1")!
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }

        let items = decoded.items
            .filter { $0.flags == sfwFlag }
            // Pinned posts have an artificially high value and would fill the widget for days.
            .filter { $0.promoted <= 1_000_000_000 }
            .prefix(count)

        let thumbnails = await withTaskGroup(of: (Int, UIImage?).self) { group in
            for item in items {
                group.addTask { (item.id, await thumbnail(at: item.thumb)) }
            }
            return await group.reduce(into: [Int: UIImage]()) { $0[$1.0] = $1.1 }
        }
        return PopularPostsEntry(
            date: .now,
            posts: items.map { .init(id: $0.id, thumbnail: thumbnails[$0.id]) }
        )
    }

    private static func thumbnail(at path: String) async -> UIImage? {
        guard let url = URL(string: "https://thumb.pr0gramm.com/\(path)"),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}

struct PopularPostsGrid {
    let columns: Int
    let rows: Int
    var count: Int { columns * rows }

    init(family: WidgetFamily) {
        switch family {
        case .systemMedium: (columns, rows) = (4, 2)
        case .systemLarge: (columns, rows) = (4, 4)
        default: (columns, rows) = (2, 2)
        }
    }
}

struct PopularPostsWidgetView: View {
    let entry: PopularPostsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let grid = PopularPostsGrid(family: family)

        Group {
            if entry.posts.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "wifi.slash")
                        .font(.title2)
                    Text("Keine Verbindung")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 2) {
                    ForEach(0..<grid.rows, id: \.self) { row in
                        HStack(spacing: 2) {
                            ForEach(0..<grid.columns, id: \.self) { column in
                                cell(at: row * grid.columns + column)
                            }
                        }
                    }
                }
            }
        }
        .containerBackground(.black, for: .widget)
    }

    @ViewBuilder
    private func cell(at index: Int) -> some View {
        if entry.posts.indices.contains(index) {
            let post = entry.posts[index]
            // The small widget supports a single tap target only and opens the app.
            if family == .systemSmall {
                tile(for: post)
            } else {
                Link(destination: WidgetLink.item(post.id)) { tile(for: post) }
                    .accessibilityLabel("Beliebter Post \(index + 1)")
            }
        } else {
            Color.clear
        }
    }

    private func tile(for post: PopularPostsEntry.Post) -> some View {
        Color.white.opacity(0.08)
            .overlay {
                if let thumbnail = post.thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .clipped()
            .contentShape(.rect)
    }
}
