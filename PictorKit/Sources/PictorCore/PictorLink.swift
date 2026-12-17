import Foundation

/// iOS 版的内部链接：小组件、分享扩展用它打开 App 并说明要做什么。别的 App 也能发这种链接，所以只认下面几种写法，
/// 历史图片只认文件名。
public enum PictorLink: Equatable, Sendable {
    /// 打开相册里最近一张截图。
    case latestScreenshot
    /// 打开分享扩展刚放进收件箱的东西。
    case inbox
    /// 打开历史库（不指定哪一张）。
    case library
    /// 打开历史库里的一张图。
    case history(String)

    public static let scheme = "pictor"

    public var url: URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        switch self {
        case .latestScreenshot: parts.host = "latest"
        case .inbox: parts.host = "inbox"
        case .library: parts.host = "history"
        case let .history(name):
            parts.host = "history"
            parts.queryItems = [URLQueryItem(name: "name", value: name)]
        }
        return parts.url!
    }

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch parts.host?.lowercased() {
        case "latest": self = .latestScreenshot
        case "inbox": self = .inbox
        case "history":
            guard let name = parts.queryItems?.first(where: { $0.name == "name" })?.value else {
                self = .library
                return
            }
            guard HistoryFolder.isSafe(name) else { return nil }
            self = .history(name)
        default: return nil
        }
    }
}
