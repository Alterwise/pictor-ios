import Foundation

/// 界面文案：中文界面用前一个，其他语言用英文。跟随系统（也能在系统设置 › Pictor › 语言 单独改）。
func t(_ zh: String, _ en: String) -> String { L10n.isChinese ? zh : en }

enum L10n {
    static let isChinese: Bool = {
        if let forced = ProcessInfo.processInfo.environment["PICTOR_LANG"] { return forced.hasPrefix("zh") }
        return (Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
    }()
}
