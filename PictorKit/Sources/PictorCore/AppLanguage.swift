/// 界面语言：跟随系统、英文、中文。
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case english = "en"
    case chinese = "zh-Hans"

    /// 对应的 .lproj 语言代码；跟随系统时为 nil。
    public var localizationCode: String? {
        self == .system ? nil : rawValue
    }
}
