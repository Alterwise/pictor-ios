import CoreGraphics

/// 截图工具条上的标注工具。rawValue 用来存每种工具上次的样式，不要改。
public enum AnnotationTool: String, CaseIterable, Sendable {
    case rectangle, ellipse, arrow, line, pen, highlighter, text, counter
    case mosaic, blur, magnifier, spotlight, crop, measure

    /// 截图时按这个字母切到这个工具（正在输文字时不生效）。
    public var letter: Character {
        switch self {
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .arrow: return "a"
        case .line: return "l"
        case .pen: return "p"
        case .highlighter: return "h"
        case .text: return "t"
        case .counter: return "n"
        case .mosaic: return "m"
        case .blur: return "b"
        case .magnifier: return "z"
        case .spotlight: return "s"
        case .crop: return "x"
        case .measure: return "d"
        }
    }

    public static func forLetter(_ letter: Character) -> AnnotationTool? {
        allCases.first(where: { $0.letter == letter })
    }

    /// 出厂样式。
    public var defaultStyle: AnnotationStyle {
        switch self {
        case .text: return AnnotationStyle(color: .red, lineWidth: 3, fontSize: 20)
        case .counter: return AnnotationStyle(color: .red, lineWidth: 3, fontSize: 16)
        case .highlighter: return AnnotationStyle(color: .yellow, lineWidth: 16, fontSize: 16)
        case .mosaic, .blur: return AnnotationStyle(color: .black, lineWidth: 24, fontSize: 16)
        case .measure: return AnnotationStyle(color: .blue, lineWidth: 1.5, fontSize: 12)
        case .spotlight, .crop, .magnifier: return AnnotationStyle(color: .white, lineWidth: 3, fontSize: 16)
        default: return AnnotationStyle(color: .red, lineWidth: 3, fontSize: 16)
        }
    }

    /// 样式栏里有没有颜色、粗细。
    public var usesColor: Bool { ![.mosaic, .blur, .spotlight, .crop, .magnifier].contains(self) }
}
