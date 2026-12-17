import ImageIO
import PictorCore
import SwiftUI
import WidgetKit

/// 小组件「最近截图」：显示历史库里最新的几张（App 存图时顺手存的小图），点一张回 Pictor 接着标注；
/// 中号、大号上面有「最近一张截图」，点了打开相册里最新的截图。
@main
struct PictorWidgetBundle: WidgetBundle {
    var body: some Widget { RecentWidget() }
}

struct RecentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "recent", provider: RecentProvider()) { entry in
            RecentView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(t("最近截图", "Recent screenshots"))
        .description(t("在 Pictor 里完成过的图，点一张接着标注。", "Images you finished in Pictor. Tap one to keep editing."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct RecentEntry: TimelineEntry {
    struct Item: Identifiable {
        let name: String
        let date: Date
        let image: UIImage?
        var id: String { name }
    }

    let date: Date
    let items: [Item]
}

struct RecentProvider: TimelineProvider {
    func placeholder(in context: Context) -> RecentEntry { RecentEntry(date: Date(), items: []) }

    func getSnapshot(in context: Context, completion: @escaping (RecentEntry) -> Void) {
        completion(entry(for: context.family))
    }

    /// App 存图、删图时会叫小组件刷新；保险起见每小时也刷一次。
    func getTimeline(in context: Context, completion: @escaping (Timeline<RecentEntry>) -> Void) {
        completion(Timeline(entries: [entry(for: context.family)], policy: .after(Date().addingTimeInterval(3600))))
    }

    private func entry(for family: WidgetFamily) -> RecentEntry {
        let count: Int
        switch family {
        case .systemSmall: count = 1
        case .systemMedium: count = 4
        default: count = 6
        }
        // 小组件内存很小：只读 App 存好的小图，再缩到 300 像素。
        let history = HistoryFolder(root: AppGroup.container.appendingPathComponent("History", isDirectory: true))
        let items = history.files().prefix(count).map { file in
            RecentEntry.Item(name: file.path, date: file.modified, image: history.thumbURL(file.path).flatMap { Self.small($0) })
        }
        return RecentEntry(date: Date(), items: Array(items))
    }

    private static func small(_ url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 300,
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

struct RecentView: View {
    let entry: RecentEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.items.isEmpty {
            empty
        } else if family == .systemSmall, let item = entry.items.first {
            thumb(item).widgetURL(PictorLink.history(item.name).url)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(t("最近", "Recent")).font(.headline)
                    Spacer()
                    Link(destination: PictorLink.latestScreenshot.url) {
                        Label(t("最近一张截图", "Latest screenshot"), systemImage: "camera.viewfinder").font(.caption.bold())
                    }
                }
                let columns = family == .systemMedium ? 4 : 3
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    ForEach(entry.items) { item in
                        Link(destination: PictorLink.history(item.name).url) { thumb(item) }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "camera.viewfinder").font(.title2).foregroundStyle(.tint)
            Text(t("在 Pictor 里完成的图会出现在这里", "Images you finish in Pictor show up here"))
                .font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .widgetURL(PictorLink.latestScreenshot.url)
    }

    private func thumb(_ item: RecentEntry.Item) -> some View {
        Color.white
            .overlay(alignment: .top) {
                if let image = item.image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .bottomLeading) {
                if family == .systemSmall {
                    Text(item.date, format: .dateTime.hour().minute()).font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.55), in: Capsule()).padding(6)
                }
            }
            .aspectRatio(family == .systemSmall ? nil : 0.62, contentMode: .fit)
    }
}
