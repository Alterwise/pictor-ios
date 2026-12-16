import CoreGraphics
import Foundation

/// 颜色，0～1。
public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    public static let red = RGBA(r: 1, g: 0.23, b: 0.19)
    public static let orange = RGBA(r: 1, g: 0.58, b: 0)
    public static let yellow = RGBA(r: 1, g: 0.8, b: 0)
    public static let green = RGBA(r: 0.2, g: 0.78, b: 0.35)
    public static let blue = RGBA(r: 0, g: 0.48, b: 1)
    public static let black = RGBA(r: 0, g: 0, b: 0)
    public static let white = RGBA(r: 1, g: 1, b: 1)

    /// 工具条上的 6 个预设色。
    public static let presets: [RGBA] = [.red, .orange, .yellow, .green, .blue, .black]
}

/// 标注的样式。
public struct AnnotationStyle: Codable, Hashable, Sendable {
    public var color: RGBA
    /// 线宽（点）。
    public var lineWidth: CGFloat
    /// 文字和序号的字号（点）。
    public var fontSize: CGFloat
    /// 方框、椭圆是否填充。
    public var filled: Bool

    public init(color: RGBA, lineWidth: CGFloat, fontSize: CGFloat, filled: Bool = false) {
        self.color = color
        self.lineWidth = lineWidth
        self.fontSize = fontSize
        self.filled = filled
    }
}

/// 一个标注画的是什么。坐标是画布里的点（左上原点）。
public enum AnnotationShape: Equatable, Sendable {
    case rectangle(CGRect)
    case ellipse(CGRect)
    case arrow(from: CGPoint, to: CGPoint)
    case line(from: CGPoint, to: CGPoint)
    case pen([CGPoint])
    case highlighter([CGPoint])
    /// size 是文字排好后占的大小，由界面量好传进来（核心库不碰字体）。
    case text(origin: CGPoint, string: String, size: CGSize)
    /// 序号。number 由文档自动编，加进来时传什么都行。
    case counter(center: CGPoint, number: Int)
    case mosaic(CGRect)
    case blur(CGRect)
    /// 用画笔涂的马赛克 / 模糊，width 是笔刷宽度。
    case mosaicBrush([CGPoint], width: CGFloat)
    case blurBrush([CGPoint], width: CGFloat)
    /// 放大镜：把 source 这块放大 zoom 倍，画在以 center 为圆心的圆里。
    case magnifier(source: CGRect, center: CGPoint, zoom: CGFloat)
    /// 聚光灯：这块亮，其余变暗。
    case spotlight(CGRect)
    case measureLine(from: CGPoint, to: CGPoint)
    case measureRect(CGRect)

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> AnnotationShape {
        func p(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + dx, y: point.y + dy) }
        func r(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: dx, dy: dy) }
        switch self {
        case let .rectangle(rect): return .rectangle(r(rect))
        case let .ellipse(rect): return .ellipse(r(rect))
        case let .arrow(a, b): return .arrow(from: p(a), to: p(b))
        case let .line(a, b): return .line(from: p(a), to: p(b))
        case let .pen(points): return .pen(points.map(p))
        case let .highlighter(points): return .highlighter(points.map(p))
        case let .text(origin, string, size): return .text(origin: p(origin), string: string, size: size)
        case let .counter(center, number): return .counter(center: p(center), number: number)
        case let .mosaic(rect): return .mosaic(r(rect))
        case let .blur(rect): return .blur(r(rect))
        case let .mosaicBrush(points, width): return .mosaicBrush(points.map(p), width: width)
        case let .blurBrush(points, width): return .blurBrush(points.map(p), width: width)
        case let .magnifier(source, center, zoom): return .magnifier(source: r(source), center: p(center), zoom: zoom)
        case let .spotlight(rect): return .spotlight(r(rect))
        case let .measureLine(a, b): return .measureLine(from: p(a), to: p(b))
        case let .measureRect(rect): return .measureRect(r(rect))
        }
    }
}

/// 一个标注。
public struct Annotation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var shape: AnnotationShape
    public var style: AnnotationStyle

    public init(id: UUID = UUID(), shape: AnnotationShape, style: AnnotationStyle) {
        self.id = id
        self.shape = shape
        self.style = style
    }
}

/// 标注的几何：命中判断、序号圆的大小。
public enum AnnotationGeometry {
    /// 序号圆的半径：跟字号走，最小 10 点。
    public static func counterRadius(for style: AnnotationStyle) -> CGFloat {
        max(10, style.fontSize * 0.75)
    }

    /// 放大镜圆的半径。
    public static func magnifierRadius(source: CGRect, zoom: CGFloat) -> CGFloat {
        max(source.width, source.height) * zoom / 2
    }

    static func hits(_ annotation: Annotation, _ point: CGPoint, tolerance: CGFloat) -> Bool {
        let style = annotation.style
        let reach = style.lineWidth / 2 + tolerance
        switch annotation.shape {
        case let .rectangle(rect):
            if style.filled { return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
            return outlineHits(rect, point, reach: reach)
        case let .ellipse(rect):
            if style.filled { return ellipseContains(rect.insetBy(dx: -tolerance, dy: -tolerance), point) }
            return ellipseContains(rect.insetBy(dx: -reach, dy: -reach), point)
                && !ellipseContains(rect.insetBy(dx: reach, dy: reach), point)
        case let .arrow(a, b):
            // 渐粗箭头：按实际轮廓判断，头那块宽，点在头上也能选中。
            return ArrowGeometry(from: a, to: b, lineWidth: style.lineWidth).contains(point, tolerance: tolerance)
                || distance(point, a, b) <= tolerance
        case let .line(a, b), let .measureLine(a, b):
            return distance(point, a, b) <= reach
        case let .pen(points), let .highlighter(points):
            return polylineDistance(point, points) <= reach
        case let .mosaicBrush(points, width), let .blurBrush(points, width):
            return polylineDistance(point, points) <= width / 2 + tolerance
        case let .text(origin, _, size):
            return CGRect(origin: origin, size: size).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case let .counter(center, _):
            return hypot(point.x - center.x, point.y - center.y) <= counterRadius(for: style) + tolerance
        case let .mosaic(rect), let .blur(rect), let .spotlight(rect), let .measureRect(rect):
            return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case let .magnifier(source, center, zoom):
            return hypot(point.x - center.x, point.y - center.y) <= magnifierRadius(source: source, zoom: zoom) + tolerance
        }
    }

    private static func outlineHits(_ rect: CGRect, _ point: CGPoint, reach: CGFloat) -> Bool {
        let outer = rect.insetBy(dx: -reach, dy: -reach)
        let inner = rect.insetBy(dx: reach, dy: reach)
        return outer.contains(point) && (inner.isNull || inner.isEmpty || !inner.contains(point))
    }

    private static func ellipseContains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        guard rect.width > 0, rect.height > 0 else { return false }
        let dx = (point.x - rect.midX) / (rect.width / 2)
        let dy = (point.y - rect.midY) / (rect.height / 2)
        return dx * dx + dy * dy <= 1
    }

    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    private static func polylineDistance(_ p: CGPoint, _ points: [CGPoint]) -> CGFloat {
        guard let first = points.first else { return .infinity }
        guard points.count > 1 else { return hypot(p.x - first.x, p.y - first.y) }
        var best = CGFloat.infinity
        for i in 1..<points.count { best = min(best, distance(p, points[i - 1], points[i])) }
        return best
    }
}
