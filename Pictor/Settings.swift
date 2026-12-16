import Foundation
import PictorCore
import PictorRender

/// 每种工具上次用的样式、导出格式，存在 UserDefaults。
@MainActor
final class StyleStore: AnnotationStyleStore {
    static let shared = StyleStore()
    private let defaults = UserDefaults.standard

    func style(for tool: AnnotationTool) -> AnnotationStyle {
        guard let data = defaults.data(forKey: "style." + tool.rawValue),
              let style = try? JSONDecoder().decode(AnnotationStyle.self, from: data) else { return tool.defaultStyle }
        return style
    }

    func setStyle(_ style: AnnotationStyle, for tool: AnnotationTool) {
        defaults.set(try? JSONEncoder().encode(style), forKey: "style." + tool.rawValue)
    }
}

enum ExportFormat: String, CaseIterable, Identifiable {
    case png, jpg, heic
    var id: String { rawValue }
    var title: String { rawValue.uppercased() }

    static var current: ExportFormat {
        get { ExportFormat(rawValue: UserDefaults.standard.string(forKey: "exportFormat") ?? "") ?? .png }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "exportFormat") }
    }
}

extension AnnotationTool {
    var symbol: String {
        switch self {
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .counter: return "1.circle"
        case .mosaic: return "checkerboard.rectangle"
        case .blur: return "drop"
        case .magnifier: return "plus.magnifyingglass"
        case .spotlight: return "flashlight.on.fill"
        case .crop: return "crop"
        case .measure: return "ruler"
        }
    }

    var title: String {
        switch self {
        case .rectangle: return t("方框", "Rectangle")
        case .ellipse: return t("椭圆", "Ellipse")
        case .arrow: return t("箭头", "Arrow")
        case .line: return t("直线", "Line")
        case .pen: return t("画笔", "Pen")
        case .highlighter: return t("高亮笔", "Highlighter")
        case .text: return t("文字", "Text")
        case .counter: return t("序号", "Counter")
        case .mosaic: return t("马赛克", "Mosaic")
        case .blur: return t("模糊", "Blur")
        case .magnifier: return t("放大镜", "Magnifier")
        case .spotlight: return t("聚光灯", "Spotlight")
        case .crop: return t("裁剪", "Crop")
        case .measure: return t("测量", "Measure")
        }
    }
}
