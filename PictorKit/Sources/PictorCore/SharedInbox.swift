import Foundation

/// 分享扩展和 App 之间的收件箱：扩展把图（或录屏）放进共用文件夹，App 打开时取走。
/// 一次分享是一个子文件夹，里面按顺序编号；写完才改成正式的名字，App 不会读到写了一半的。
public struct SharedInbox: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    private static let prefix = "batch-"

    /// 放进一批文件，返回这一批的文件夹。files 是（内容，扩展名）。
    @discardableResult
    public func put(_ files: [(data: Data, ext: String)], now: Date = Date()) throws -> URL {
        try put(count: files.count, now: now) { index, stem in
            let ext = Self.cleanExtension(files[index].ext)
            try files[index].data.write(to: stem.appendingPathExtension(ext))
        }
    }

    /// 录屏很大，不读进内存，直接拷文件。
    @discardableResult
    public func put(copying urls: [URL], now: Date = Date()) throws -> URL {
        try put(count: urls.count, now: now) { index, stem in
            let ext = Self.cleanExtension(urls[index].pathExtension)
            try FileManager.default.copyItem(at: urls[index], to: stem.appendingPathExtension(ext))
        }
    }

    private func put(count: Int, now: Date, write: (Int, URL) throws -> Void) throws -> URL {
        let fm = FileManager.default
        let token = String(format: "%013.0f-%@", now.timeIntervalSince1970 * 1000, UUID().uuidString)
        let draft = folder.appendingPathComponent("draft-" + token, isDirectory: true)
        try fm.createDirectory(at: draft, withIntermediateDirectories: true)
        do {
            for index in 0..<count { try write(index, draft.appendingPathComponent(String(format: "%03d", index))) }
            let final = folder.appendingPathComponent(Self.prefix + token, isDirectory: true)
            try fm.moveItem(at: draft, to: final)
            return final
        } catch {
            try? fm.removeItem(at: draft)
            throw error
        }
    }

    /// 最新的一批，文件按放进来的顺序；没有返回空。更早没取走的一起清掉（用户看的是刚分享的那次）。
    /// 取完要用的内容以后调 clear。
    public func latest() -> [URL] {
        let batches = self.batches()
        guard let last = batches.last else { return [] }
        for old in batches.dropLast() { try? FileManager.default.removeItem(at: old) }
        let files = (try? FileManager.default.contentsOfDirectory(at: last, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// 取走一批后清掉它所在的文件夹。只删收件箱里的东西。
    public func clear(_ files: [URL]) {
        for batch in Set(files.map { $0.deletingLastPathComponent().standardizedFileURL }) where
            batch.deletingLastPathComponent().path == folder.standardizedFileURL.path
            && batch.lastPathComponent.hasPrefix(Self.prefix) {
            try? FileManager.default.removeItem(at: batch)
        }
    }

    private func batches() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.lastPathComponent.hasPrefix(Self.prefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// 扩展名来自别的 App，只留字母和数字，免得拼出奇怪的路径。
    static func cleanExtension(_ ext: String) -> String {
        let kept = ext.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
        let clean = String(String.UnicodeScalarView(kept.prefix(8)))
        return clean.isEmpty ? "dat" : clean
    }
}
