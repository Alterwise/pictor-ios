import Foundation
import PictorCore

/// App、分享扩展、小组件共用的文件夹。
/// App Group 的名字在工程设置里由 PICTOR_BUNDLE_ID 推出来，写进三边的 Info.plist，这里读出来，换 Bundle ID 时不用改代码。
enum AppGroup {
    private static let identifier = Bundle.main.object(forInfoDictionaryKey: "PictorAppGroup") as? String ?? ""

    /// 共用文件夹；签名里没带上 App Group 时是 nil。
    static let shared: URL? = identifier.isEmpty ? nil
        : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)

    /// 没有 App Group 时退回自己的文件夹：历史照样能用，只是分享扩展和小组件看不到。
    static let container: URL = shared
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pictor", isDirectory: true)

    static var inbox: SharedInbox { SharedInbox(folder: container.appendingPathComponent("Inbox", isDirectory: true)) }
    static var history: HistoryFolder { HistoryFolder(root: container.appendingPathComponent("History", isDirectory: true)) }
}
