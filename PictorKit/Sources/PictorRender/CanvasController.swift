import CoreGraphics
import CoreText
import Foundation
import PictorCore

/// 每种工具上次用的样式存在哪：Mac 是 AppSettings，iOS 是 UserDefaults。
@MainActor
public protocol AnnotationStyleStore: AnyObject {
    func style(for tool: AnnotationTool) -> AnnotationStyle
    func setStyle(_ style: AnnotationStyle, for tool: AnnotationTool)
}

/// 画布上的标注交互：用当前工具新建标注，选中、拖动、改大小、删除，撤销重做。坐标是画布里的点（左上原点）。
@MainActor
public final class CanvasController {
    public let model: CanvasModel
    private let settings: AnnotationStyleStore

    /// 当前工具；nil 表示没选工具（这时在选区里拖动是挪选区，点标注是选中它）。
    public var tool: AnnotationTool? {
        didSet {
            interaction = .none
            if tool != nil { selectedID = nil }
            onChange?()
        }
    }
    /// 马赛克、模糊用画笔涂（否则拖框）。
    public var brushMode = false { didSet { onChange?() } }
    /// 测量量矩形（否则量直线）。
    public var measureRectMode = false { didSet { onChange?() } }
    /// 抓控制点、点中标注的范围（画布里的点）。Mac 用鼠标，默认就够；手机上手指粗、画布又缩小显示，由外面按缩放调大。
    public var handleReach: CGFloat = 7
    public var hitSlop: CGFloat = 4
    /// 选中框、控制点画多大（画布里 1 点的倍数）。画布缩小显示时由外面调大，看起来才是正常大小。
    public var chromeScale: CGFloat = 1
    public private(set) var selectedID: UUID? { didSet { onSelectionChanged?() } }

    public var onChange: (() -> Void)?
    public var onSelectionChanged: (() -> Void)?
    /// 要编辑文字：已有的文字（id 不为空）或在某处新建。
    public var onEditText: ((UUID?, CGPoint, String, AnnotationStyle) -> Void)?
    /// 裁剪了（画布大小、偏移变了）。
    public var onCanvasResized: (() -> Void)?

    private enum EndPoint { case start, end }
    private enum Interaction {
        case none
        case creating(AnnotationTool, start: CGPoint, current: CGPoint, points: [CGPoint])
        case moving(UUID, start: CGPoint, current: CGPoint)
        case resizingRect(UUID, SelectionHandle, current: CGPoint)
        case movingEndpoint(UUID, EndPoint, current: CGPoint)
    }
    private var interaction: Interaction = .none

    /// 正在编辑的文字标注，画的时候先藏起来。
    public var hiddenWhileEditing: UUID? { didSet { onChange?() } }

    public init(model: CanvasModel, settings: AnnotationStyleStore) {
        self.model = model
        self.settings = settings
    }

    public var document: AnnotationDocument { model.document }
    public var isBusy: Bool { if case .none = interaction { return false } else { return true } }

    /// 样式栏显示的样式：选中了标注就是它的，否则是当前工具的。
    public var currentStyle: AnnotationStyle {
        if let selectedID, let item = model.document.item(selectedID) { return item.style }
        return tool.map { settings.style(for: $0) } ?? AnnotationStyle(color: .red, lineWidth: 3, fontSize: 16)
    }

    /// 样式栏对应哪个工具：选中标注时按标注的种类算。
    public var styleTool: AnnotationTool? {
        if let selectedID, let item = model.document.item(selectedID) { return Self.tool(for: item.shape) }
        return tool
    }

    /// merging：拖滑块时传 true，一次拖动只算一步撤销；松手时调 endStyleRun。
    public func applyStyle(_ style: AnnotationStyle, merging: Bool = false) {
        if let selectedID {
            model.document.setStyle(selectedID, style: style, merging: merging)
            if let tool = styleTool { settings.setStyle(style, for: tool) }
        } else if let tool {
            settings.setStyle(style, for: tool)
        }
        onChange?()
    }

    public func endStyleRun() { model.document.endStyleRun() }

    // MARK: - 鼠标

    /// 在画布上按下。返回 false 表示这一下不归画布管（比如没选工具又没点中标注，由外面挪选区）。
    public func mouseDown(at p: CGPoint, clickCount: Int, shift: Bool) -> Bool {
        // 先看是不是在拖已选中标注的控制点。
        if let selectedID, let item = model.document.item(selectedID), let grab = handle(of: item, at: p) {
            switch grab {
            case let .rect(handle): interaction = .resizingRect(selectedID, handle, current: p)
            case let .endpoint(end): interaction = .movingEndpoint(selectedID, end, current: p)
            }
            return true
        }
        // 没选工具时，点到哪个标注就选中哪个；选了工具时，只有点到同一种工具画的标注才选中（方便接着调），
        // 免得从别的标注边上开始画时把它拖走了。
        let hit = model.document.hitTest(p, tolerance: tool == nil ? hitSlop : 1).flatMap { id -> UUID? in
            guard let tool else { return id }
            guard let item = model.document.item(id), Self.tool(for: item.shape) == tool,
                  !([.pen, .highlighter, .crop].contains(tool) || ([.mosaic, .blur].contains(tool) && brushMode)) else { return nil }
            return id
        }
        if let hit {
            if clickCount >= 2, let item = model.document.item(hit), case let .text(origin, string, _) = item.shape {
                onEditText?(hit, origin, string, item.style)
                return true
            }
            selectedID = hit
            interaction = .moving(hit, start: p, current: p)
            onChange?()
            return true
        }
        selectedID = nil
        guard let tool else {
            onChange?()
            return false
        }
        switch tool {
        case .text:
            onEditText?(nil, p, "", settings.style(for: .text))
        case .counter:
            model.document.add(.counter(center: p, number: 0), style: settings.style(for: .counter))
        default:
            interaction = .creating(tool, start: p, current: p, points: [p])
        }
        onChange?()
        return true
    }

    public func mouseDragged(to p: CGPoint, shift: Bool) {
        switch interaction {
        case .none:
            return
        case let .creating(tool, start, _, points):
            var current = p
            if shift { current = constrained(start: start, to: p, tool: tool) }
            interaction = .creating(tool, start: start, current: current, points: points + [p])
        case let .moving(id, start, _):
            interaction = .moving(id, start: start, current: p)
        case let .resizingRect(id, handle, _):
            interaction = .resizingRect(id, handle, current: p)
        case let .movingEndpoint(id, end, _):
            interaction = .movingEndpoint(id, end, current: p)
        }
        onChange?()
    }

    public func mouseUp(at p: CGPoint, shift: Bool) {
        let finished = interaction
        interaction = .none
        switch finished {
        case .none:
            break
        case let .creating(tool, start, current, points):
            if let shape = shape(for: tool, start: start, current: current, points: points) {
                if tool == .crop, case let .rectangle(rect) = shape {
                    model.document.crop(to: rect)
                    onCanvasResized?()
                } else {
                    model.document.add(shape, style: settings.style(for: tool))
                }
            }
        case let .moving(id, start, current):
            let delta = CGVector(dx: current.x - start.x, dy: current.y - start.y)
            if abs(delta.dx) > 0.5 || abs(delta.dy) > 0.5 { model.document.move(id, by: delta) }
        case .resizingRect, .movingEndpoint:
            if let (id, shape) = liveEditedShape(for: finished) { model.document.update(id, shape: shape) }
        }
        onChange?()
    }

    /// Esc：正在画就取消这一笔，返回 true；没在画返回 false（外面会取消整次截图）。
    public func cancelInteraction() -> Bool {
        if case .none = interaction {
            if selectedID != nil {
                selectedID = nil
                onChange?()
                return true
            }
            return false
        }
        interaction = .none
        onChange?()
        return true
    }

    public func deselect() {
        guard selectedID != nil else { return }
        selectedID = nil
        onChange?()
    }

    public func deleteSelected() {
        guard let selectedID else { return }
        model.document.remove(selectedID)
        self.selectedID = nil
        onChange?()
    }

    public func undo() {
        let size = model.document.canvasSize
        model.document.undo()
        selectedID = nil
        if model.document.canvasSize != size { onCanvasResized?() }
        onChange?()
    }

    public func redo() {
        let size = model.document.canvasSize
        model.document.redo()
        selectedID = nil
        if model.document.canvasSize != size { onCanvasResized?() }
        onChange?()
    }

    /// 文字编辑结束。
    public func commitText(id: UUID?, origin: CGPoint, string: String, style: AnnotationStyle) {
        hiddenWhileEditing = nil
        let size = AnnotationRenderer.textSize(string, style: style)
        let shape = AnnotationShape.text(origin: origin, string: string, size: size)
        if let id {
            model.document.update(id, shape: shape)
        } else if !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.document.add(shape, style: style)
        }
        onChange?()
    }

    // MARK: - 画

    /// 画标注（拖动中的那个画成拖动后的样子）、正在新建的那笔、选中框。
    public func draw(in ctx: CGContext, includeMeasure: Bool = true) {
        var hidden: Set<UUID> = []
        if let hiddenWhileEditing { hidden.insert(hiddenWhileEditing) }
        let live = liveEditedShape(for: interaction)
        if let live { hidden.insert(live.0) }
        AnnotationRenderer.drawAnnotations(model, in: ctx, hiding: hidden, includeMeasure: includeMeasure)
        if let (id, shape) = live, var item = model.document.item(id) {
            item.shape = shape
            AnnotationRenderer.draw(item, model: model, in: ctx)
        }
        if case let .creating(tool, start, current, points) = interaction,
           let shape = shape(for: tool, start: start, current: current, points: points) {
            if tool == .crop, case let .rectangle(rect) = shape {
                drawCropPreview(rect, ctx: ctx)
            } else {
                AnnotationRenderer.draw(Annotation(shape: shape, style: settings.style(for: tool)), model: model, in: ctx)
            }
        }
        if let selectedID, var item = model.document.item(selectedID), hiddenWhileEditing != selectedID {
            if let live, live.0 == selectedID { item.shape = live.1 }
            drawSelection(item, ctx: ctx)
        }
    }

    private func drawCropPreview(_ rect: CGRect, ctx: CGContext) {
        let canvas = CGRect(origin: .zero, size: model.document.canvasSize)
        ctx.saveGState()
        let path = CGMutablePath()
        path.addRect(canvas)
        path.addRect(rect)
        ctx.addPath(path)
        ctx.setFillColor(RColor.black.withAlphaComponent(0.45).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.setStrokeColor(RColor.white.cgColor)
        ctx.setLineWidth(1)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    private func drawSelection(_ item: Annotation, ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let accent = RColor.accent
        let k = chromeScale
        switch Self.editKind(item.shape) {
        case let .rect(rect):
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(k)
            ctx.setLineDash(phase: 0, lengths: [4 * k, 3 * k])
            ctx.stroke(rect.insetBy(dx: -3 * k, dy: -3 * k))
            ctx.setLineDash(phase: 0, lengths: [])
            for handle in SelectionHandle.allCases { drawKnob(Self.point(of: handle, in: rect), ctx: ctx) }
        case let .line(a, b):
            drawKnob(a, ctx: ctx)
            drawKnob(b, ctx: ctx)
        case let .box(rect):
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(k)
            ctx.setLineDash(phase: 0, lengths: [4 * k, 3 * k])
            ctx.stroke(rect.insetBy(dx: -4 * k, dy: -4 * k))
        }
    }

    private func drawKnob(_ p: CGPoint, ctx: CGContext) {
        let r = 4.5 * chromeScale
        let knob = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        ctx.setFillColor(RColor.white.cgColor)
        ctx.fillEllipse(in: knob)
        ctx.setStrokeColor(RColor.accent.cgColor)
        ctx.setLineWidth(1.5 * chromeScale)
        ctx.strokeEllipse(in: knob)
    }

    // MARK: - 几何

    private enum EditKind {
        /// 能拖八个控制点改大小的矩形类。
        case rect(CGRect)
        /// 能拖两个端点的线类。
        case line(CGPoint, CGPoint)
        /// 只能整体挪的，画个虚线框表示选中。
        case box(CGRect)
    }

    private static func editKind(_ shape: AnnotationShape) -> EditKind {
        switch shape {
        case let .rectangle(r), let .ellipse(r), let .mosaic(r), let .blur(r), let .spotlight(r), let .measureRect(r):
            return .rect(r)
        case let .arrow(a, b), let .line(a, b), let .measureLine(a, b):
            return .line(a, b)
        case let .text(origin, _, size):
            return .box(CGRect(origin: origin, size: size))
        case let .counter(center, _):
            let r: CGFloat = 14
            return .box(CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        case let .magnifier(source, center, zoom):
            let r = AnnotationGeometry.magnifierRadius(source: source, zoom: zoom)
            return .box(CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        case let .pen(points), let .highlighter(points), let .mosaicBrush(points, _), let .blurBrush(points, _):
            return .box(bounds(of: points))
        }
    }

    private static func bounds(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func point(of handle: SelectionHandle, in r: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: r.minX, y: r.minY)
        case .top: return CGPoint(x: r.midX, y: r.minY)
        case .topRight: return CGPoint(x: r.maxX, y: r.minY)
        case .right: return CGPoint(x: r.maxX, y: r.midY)
        case .bottomRight: return CGPoint(x: r.maxX, y: r.maxY)
        case .bottom: return CGPoint(x: r.midX, y: r.maxY)
        case .bottomLeft: return CGPoint(x: r.minX, y: r.maxY)
        case .left: return CGPoint(x: r.minX, y: r.midY)
        }
    }

    private enum Grab { case rect(SelectionHandle), endpoint(EndPoint) }

    private func handle(of item: Annotation, at p: CGPoint) -> Grab? {
        func distance(_ q: CGPoint) -> CGFloat { hypot(q.x - p.x, q.y - p.y) }
        switch Self.editKind(item.shape) {
        case let .rect(rect):
            // 抓最近的那个。图形小的时候收窄范围，中间还留得出地方整体拖动。
            let reach = max(7, min(handleReach, min(rect.width, rect.height) / 3))
            let nearest = SelectionHandle.allCases
                .map { ($0, distance(Self.point(of: $0, in: rect))) }
                .min { $0.1 < $1.1 }
            if let nearest, nearest.1 <= reach { return .rect(nearest.0) }
        case let .line(a, b):
            let reach = max(7, min(handleReach, hypot(b.x - a.x, b.y - a.y) / 3))
            let toStart = distance(a), toEnd = distance(b)
            if min(toStart, toEnd) <= reach { return .endpoint(toStart <= toEnd ? .start : .end) }
        case .box:
            break
        }
        return nil
    }

    /// 拖动、改大小过程中的标注样子。
    private func liveEditedShape(for interaction: Interaction) -> (UUID, AnnotationShape)? {
        switch interaction {
        case let .moving(id, start, current):
            guard let item = model.document.item(id) else { return nil }
            return (id, item.shape.offsetBy(dx: current.x - start.x, dy: current.y - start.y))
        case let .resizingRect(id, handle, current):
            guard let item = model.document.item(id), case let .rect(rect) = Self.editKind(item.shape) else { return nil }
            let huge = CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
            let resized = SelectionGeometry.resize(rect, handle: handle, to: current, within: huge)
            return (id, Self.replacingRect(item.shape, with: resized))
        case let .movingEndpoint(id, end, current):
            guard let item = model.document.item(id) else { return nil }
            return (id, Self.replacingEndpoint(item.shape, end: end, with: current))
        default:
            return nil
        }
    }

    private static func replacingRect(_ shape: AnnotationShape, with r: CGRect) -> AnnotationShape {
        switch shape {
        case .rectangle: return .rectangle(r)
        case .ellipse: return .ellipse(r)
        case .mosaic: return .mosaic(r)
        case .blur: return .blur(r)
        case .spotlight: return .spotlight(r)
        case .measureRect: return .measureRect(r)
        default: return shape
        }
    }

    private static func replacingEndpoint(_ shape: AnnotationShape, end: EndPoint, with p: CGPoint) -> AnnotationShape {
        switch shape {
        case let .arrow(a, b): return end == .start ? .arrow(from: p, to: b) : .arrow(from: a, to: p)
        case let .line(a, b): return end == .start ? .line(from: p, to: b) : .line(from: a, to: p)
        case let .measureLine(a, b): return end == .start ? .measureLine(from: p, to: b) : .measureLine(from: a, to: p)
        default: return shape
        }
    }

    /// 按住 ⇧：方框、椭圆变正方形、正圆，线和箭头吸附到 45° 的倍数。
    private func constrained(start: CGPoint, to p: CGPoint, tool: AnnotationTool) -> CGPoint {
        let dx = p.x - start.x, dy = p.y - start.y
        switch tool {
        case .rectangle, .ellipse, .mosaic, .blur, .spotlight, .crop, .magnifier:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        case .arrow, .line, .measure:
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let length = hypot(dx, dy)
            return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
        default:
            return p
        }
    }

    /// 新建中的标注：start 到 current 拖出来的样子。太小的不算。
    private func shape(for tool: AnnotationTool, start: CGPoint, current: CGPoint, points: [CGPoint]) -> AnnotationShape? {
        let rect = CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                          width: abs(current.x - start.x), height: abs(current.y - start.y))
        let bigEnough = rect.width >= 3 || rect.height >= 3
        let style = settings.style(for: tool)
        switch tool {
        case .rectangle: return bigEnough ? .rectangle(rect) : nil
        case .ellipse: return bigEnough ? .ellipse(rect) : nil
        case .arrow: return bigEnough ? .arrow(from: start, to: current) : nil
        case .line: return bigEnough ? .line(from: start, to: current) : nil
        case .pen: return .pen(points)
        case .highlighter: return .highlighter(points)
        case .mosaic: return brushMode ? .mosaicBrush(points, width: style.lineWidth) : (bigEnough ? .mosaic(rect) : nil)
        case .blur: return brushMode ? .blurBrush(points, width: style.lineWidth) : (bigEnough ? .blur(rect) : nil)
        case .spotlight: return bigEnough ? .spotlight(rect) : nil
        case .crop: return rect.width >= 8 && rect.height >= 8 ? .rectangle(rect) : nil
        case .magnifier:
            guard rect.width >= 6, rect.height >= 6 else { return nil }
            return .magnifier(source: rect, center: CGPoint(x: rect.midX, y: rect.midY), zoom: 2)
        case .measure:
            if measureRectMode { return bigEnough ? .measureRect(rect) : nil }
            return bigEnough ? .measureLine(from: start, to: current) : nil
        case .text, .counter:
            return nil
        }
    }

    public static func tool(for shape: AnnotationShape) -> AnnotationTool {
        switch shape {
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .arrow: return .arrow
        case .line: return .line
        case .pen: return .pen
        case .highlighter: return .highlighter
        case .text: return .text
        case .counter: return .counter
        case .mosaic, .mosaicBrush: return .mosaic
        case .blur, .blurBrush: return .blur
        case .magnifier: return .magnifier
        case .spotlight: return .spotlight
        case .measureLine, .measureRect: return .measure
        }
    }
}
