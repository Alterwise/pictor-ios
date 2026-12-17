import ImageIO
import PictorCore
import PictorRender
import SwiftUI
import UIKit
import WidgetKit

/// 历史库的设置。
enum HistorySettings {
    /// 记不记历史，默认记。
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "history.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "history.enabled") }
    }
    /// 保留几天，0 是一直留着（和 Mac 版一样默认一直留着）。
    static var days: Int {
        get { UserDefaults.standard.integer(forKey: "history.days") }
        set { UserDefaults.standard.set(newValue, forKey: "history.days") }
    }
}

/// 历史库：在 Pictor 里完成、分享、美化过的图都留一份，后台识别图里的文字建索引，按关键词搜。
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    let folder = AppGroup.history
    /// 全部图的文件名，新的在前。
    @Published private(set) var names: [String] = []
    /// 还没识别完文字的张数。
    @Published private(set) var pendingCount = 0
    private var index = HistoryIndex()
    private var dates: [String: Date] = [:]
    private var recognizing = false
    private let thumbnails = NSCache<NSString, UIImage>()

    private init() {
        if let data = try? Data(contentsOf: folder.indexFile), let saved = try? JSONDecoder().decode(HistoryIndex.self, from: data) {
            index = saved
        }
        folder.clean(keepingDays: HistorySettings.days)
        refresh()
    }

    /// 和文件夹对齐，再在后台识别新图的文字。
    func refresh() {
        let files = folder.files()
        let pending = index.sync(files)
        dates = Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0.modified) })
        if names != files.map(\.path) { names = files.map(\.path) }
        pendingCount = pending.count
        save()
        recognize()
    }

    /// 记一张图，返回文件名。replacing：同一次编辑的上一份，换掉它。force：关了历史也要留（没保存的标注被别的图顶掉时）。
    @discardableResult
    func record(_ image: CGImage, data: Data, replacing old: String? = nil, force: Bool = false) -> String? {
        guard HistorySettings.enabled || force else { return nil }
        let thumb = ImageFiles.thumbnailJPEG(image)
        guard let name = try? folder.add(data, thumb: thumb, ext: ExportFormat.current.rawValue, replacing: old) else { return nil }
        thumbnails.removeObject(forKey: name as NSString)
        refresh()
        WidgetCenter.shared.reloadAllTimelines()
        return name
    }

    func delete(_ names: [String]) {
        folder.remove(names)
        refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func deleteAll() { delete(names) }

    /// 改了保留天数：马上按新的清一次。
    func applyRetention() {
        guard !folder.clean(keepingDays: HistorySettings.days).isEmpty else { return }
        refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func search(_ query: String) -> [String] { index.search(query).filter { dates[$0] != nil } }

    func date(of name: String) -> Date { dates[name] ?? .distantPast }

    /// 搜索结果下面显示命中的那一行字。
    func snippet(for name: String, query: String) -> String? {
        guard let keyword = query.split(whereSeparator: \.isWhitespace).first, let text = index.text(for: name) else { return nil }
        return text.split(separator: "\n").map(String.init)
            .first { $0.range(of: keyword, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    func image(_ name: String) -> CGImage? { folder.imageURL(name).flatMap { ImageFiles.load($0) } }

    func thumbnail(_ name: String) -> UIImage? {
        if let cached = thumbnails.object(forKey: name as NSString) { return cached }
        var image = folder.thumbURL(name).flatMap { UIImage(contentsOfFile: $0.path) }
        if image == nil, let url = folder.imageURL(name), let cg = ImageFiles.load(url, maxPixel: 1200),
           let data = ImageFiles.thumbnailJPEG(cg) {
            // 小图丢了就补一张。
            if let thumb = folder.thumbURL(name) { try? data.write(to: thumb, options: .atomic) }
            image = UIImage(data: data)
        }
        if let image { thumbnails.setObject(image, forKey: name as NSString) }
        return image
    }

    private func recognize() {
        guard !recognizing else { return }
        recognizing = true
        Task {
            while let name = index.sync(folder.files()).first {
                var text = ""
                if let url = folder.imageURL(name), let image = ImageFiles.load(url, maxPixel: 4096) {
                    text = TextRecognizer.text(of: await TextRecognizer.recognize(image))
                }
                index.setText(text, for: name)
                pendingCount = max(0, pendingCount - 1)
                save()
            }
            pendingCount = 0
            recognizing = false
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? FileManager.default.createDirectory(at: folder.root, withIntermediateDirectories: true)
        try? data.write(to: folder.indexFile, options: .atomic)
    }
}
