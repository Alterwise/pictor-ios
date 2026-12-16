/// 截图工具条上的「长截图」按钮：用当前选区直接开始长截图，不用重新框选。
/// 长截图要重新采集屏幕上这块内容，所以已经画了标注或裁剪过时先禁用（转过去标注会丢）；
/// 重新编辑的图背后没有可滚的屏幕内容，不显示这个按钮。
public enum ScrollConversion: Equatable, Sendable {
    case hidden
    case disabled
    case enabled

    /// 这张图是从哪来的。
    public enum Source: Equatable, Sendable {
        /// 框选的区域（含全屏、上次区域、预设尺寸）。
        case area
        /// 点选的窗口：按窗口在屏上的范围滚动采集。
        case window
        /// 重新编辑一张截好的图。
        case reedit
    }

    public static func state(source: Source, hasEdits: Bool) -> ScrollConversion {
        switch source {
        case .reedit: return .hidden
        case .area, .window: return hasEdits ? .disabled : .enabled
        }
    }

    /// 悬停说明：第一行名称和快捷键（没设快捷键就不写），第二行说明这个按钮做什么、或者为什么现在不能用。
    public static func tip(title: String, shortcut: String?, line: String) -> String {
        let head = shortcut.map { "\(title)  \($0)" } ?? title
        return "\(head)\n\(line)"
    }
}
