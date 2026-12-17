import Foundation

/// iOS 版的历史库：App 和小组件共用的一个文件夹。Images 放图，Thumbs 放同名的小图（小组件内存小，只读小图）。
public struct HistoryFolder: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var images: URL { root.appendingPathComponent("Images", isDirectory: true) }
    public var thumbs: URL { root.appendingPathComponent("Thumbs", isDirectory: true) }
    public var indexFile: URL { root.appendingPathComponent("index.json") }

    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic"]

    /// 名字从链接、小组件里传进来，只认文件夹里的普通文件名，不认带路径的。
    public static func isSafe(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 200 && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
            && !name.contains("\0") && imageExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    public func imageURL(_ name: String) -> URL? {
        Self.isSafe(name) ? images.appendingPathComponent(name) : nil
    }

    public func thumbURL(_ name: String) -> URL? {
        Self.isSafe(name) ? thumbs.appendingPathComponent(name + ".jpg") : nil
    }

    /// 存一张图，返回文件名。replacing：同一次编辑又点了一次「完成」，换掉上一份，不留两张。
    public func add(_ image: Data, thumb: Data?, ext: String, now: Date = Date(), timeZone: TimeZone = .current,
                    replacing old: String? = nil) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: images, withIntermediateDirectories: true)
        try fm.createDirectory(at: thumbs, withIntermediateDirectories: true)
        if let old { remove([old]) }
        let existing = Set((try? fm.contentsOfDirectory(atPath: images.path)) ?? [])
        let name = FileNamer.name(for: now, extension: ext, timeZone: timeZone, existing: existing)
        let url = images.appendingPathComponent(name)
        try image.write(to: url, options: .atomic)
        try? fm.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
        if let thumb, let thumbURL = thumbURL(name) { try? thumb.write(to: thumbURL, options: .atomic) }
        return name
    }

    public func remove(_ names: [String]) {
        for name in names {
            for url in [imageURL(name), thumbURL(name)].compactMap({ $0 }) { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// 现有的图，新的在前。
    public func files() -> [StoredFile] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: images, includingPropertiesForKeys: Array(keys),
                                                                 options: [.skipsHiddenFiles])) ?? []
        return urls.compactMap { url -> StoredFile? in
            guard Self.isSafe(url.lastPathComponent), let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, let date = values.contentModificationDate else { return nil }
            return StoredFile(path: url.lastPathComponent, modified: date)
        }
        .sorted { ($0.modified, $0.path) > ($1.modified, $1.path) }
    }

    /// 删掉早于 N 天的图，返回删掉的名字。days ≤ 0 什么都不删。
    @discardableResult
    public func clean(keepingDays days: Int, now: Date = Date()) -> [String] {
        let expired = Retention.expired(files(), keepingDays: days, now: now).map(\.path)
        remove(expired)
        return expired
    }
}
