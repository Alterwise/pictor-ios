import Foundation

/// 保存文件夹里的一个文件。
public struct StoredFile: Equatable, Sendable {
    public var path: String
    public var modified: Date

    public init(path: String, modified: Date) {
        self.path = path
        self.modified = modified
    }
}

/// 保留期：早于 N 天（严格早于）的文件要清理。N ≤ 0 时什么都不清。
public enum Retention {
    public static func expired(_ files: [StoredFile], keepingDays days: Int, now: Date) -> [StoredFile] {
        guard days > 0 else { return [] }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return files.filter { $0.modified < cutoff }
    }
}
