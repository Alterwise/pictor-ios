import CoreGraphics
import Foundation

/// 一张截图上的全部标注，带撤销重做。坐标是画布里的点（左上原点）。
/// 裁剪也进撤销栈：canvasSize 是裁剪后的大小，cropOrigin 是裁剪框在原始画布里的左上角。
public struct AnnotationDocument: Sendable {
    private struct State: Sendable {
        var items: [Annotation]
        var canvasSize: CGSize
        var cropOrigin: CGPoint
    }

    private var state: State
    /// 打开时画布多大（判断裁剪过没有）。
    private let originalSize: CGSize
    private var undoStack: [State] = []
    private var redoStack: [State] = []
    /// 正在连续改样式（拖粗细滑块）的是哪个标注：这一串算一步撤销。
    private var styleRun: UUID?
    /// 内容每变一次（含撤销、重做）加一：外面用它判断上次保存以后改过没有。
    public private(set) var changeCount = 0

    public init(canvasSize: CGSize) {
        state = State(items: [], canvasSize: canvasSize, cropOrigin: .zero)
        originalSize = canvasSize
    }

    public var items: [Annotation] { state.items }
    public var canvasSize: CGSize { state.canvasSize }
    public var cropOrigin: CGPoint { state.cropOrigin }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var isEmpty: Bool { state.items.isEmpty && state.cropOrigin == .zero && !canUndo }
    /// 图上现在有没有改动：有标注，或者裁剪过（撤销回原样就算没有）。
    public var hasEdits: Bool { !state.items.isEmpty || state.cropOrigin != .zero || state.canvasSize != originalSize }

    /// 下一个序号是几。
    public var nextCounterNumber: Int {
        state.items.reduce(0) { count, item in
            if case .counter = item.shape { return count + 1 }
            return count
        } + 1
    }

    public func item(_ id: UUID) -> Annotation? {
        state.items.first(where: { $0.id == id })
    }

    /// 加一个标注，返回它的 id。序号自动编成下一个数。
    @discardableResult
    public mutating func add(_ shape: AnnotationShape, style: AnnotationStyle) -> UUID {
        var shape = shape
        if case let .counter(center, _) = shape { shape = .counter(center: center, number: nextCounterNumber) }
        let annotation = Annotation(shape: shape, style: style)
        change { $0.items.append(annotation) }
        return annotation.id
    }

    /// 一次加好几个（比如自动打码），算一步撤销。
    @discardableResult
    public mutating func add(contentsOf shapes: [AnnotationShape], style: AnnotationStyle) -> [UUID] {
        guard !shapes.isEmpty else { return [] }
        let annotations = shapes.map { Annotation(shape: $0, style: style) }
        change { $0.items.append(contentsOf: annotations) }
        return annotations.map(\.id)
    }

    /// 换掉某个标注画的东西（拖完、改完文字时调一次）。文字改成空的就删掉。
    public mutating func update(_ id: UUID, shape: AnnotationShape) {
        guard let index = state.items.firstIndex(where: { $0.id == id }) else { return }
        if case let .text(_, string, _) = shape, string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            remove(id)
            return
        }
        var shape = shape
        if case let .counter(center, _) = shape, case let .counter(_, number) = state.items[index].shape {
            shape = .counter(center: center, number: number)
        }
        change { $0.items[index].shape = shape }
    }

    /// merging：拖滑块时一路传 true，同一个标注连续的改动只算一步撤销；松手时调 endStyleRun。
    public mutating func setStyle(_ id: UUID, style: AnnotationStyle, merging: Bool = false) {
        guard let index = state.items.firstIndex(where: { $0.id == id }) else { return }
        if merging, styleRun == id {
            state.items[index].style = style
            changeCount += 1
            return
        }
        change { $0.items[index].style = style }
        if merging { styleRun = id }
    }

    public mutating func endStyleRun() { styleRun = nil }

    public mutating func move(_ id: UUID, by delta: CGVector) {
        guard let index = state.items.firstIndex(where: { $0.id == id }) else { return }
        change { $0.items[index].shape = $0.items[index].shape.offsetBy(dx: delta.dx, dy: delta.dy) }
    }

    /// 删掉一个标注；删的是序号时，后面的序号重新从 1 排。
    public mutating func remove(_ id: UUID) {
        guard state.items.contains(where: { $0.id == id }) else { return }
        change { state in
            state.items.removeAll(where: { $0.id == id })
            Self.renumberCounters(&state.items)
        }
    }

    /// 裁剪到 rect（当前画布坐标，超出画布的部分去掉）。所有标注跟着平移。
    public mutating func crop(to rect: CGRect) {
        let clipped = rect.intersection(CGRect(origin: .zero, size: state.canvasSize))
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { return }
        change { state in
            state.items = state.items.map {
                var item = $0
                item.shape = item.shape.offsetBy(dx: -clipped.minX, dy: -clipped.minY)
                return item
            }
            state.canvasSize = clipped.size
            state.cropOrigin = CGPoint(x: state.cropOrigin.x + clipped.minX, y: state.cropOrigin.y + clipped.minY)
        }
    }

    /// 点中的最上面那个标注。
    public func hitTest(_ point: CGPoint, tolerance: CGFloat) -> UUID? {
        state.items.last(where: { AnnotationGeometry.hits($0, point, tolerance: tolerance) })?.id
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        styleRun = nil
        changeCount += 1
        redoStack.append(state)
        state = previous
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        styleRun = nil
        changeCount += 1
        undoStack.append(state)
        state = next
    }

    private mutating func change(_ body: (inout State) -> Void) {
        undoStack.append(state)
        redoStack.removeAll()
        styleRun = nil
        changeCount += 1
        body(&state)
    }

    private static func renumberCounters(_ items: inout [Annotation]) {
        var number = 1
        for index in items.indices {
            if case let .counter(center, _) = items[index].shape {
                items[index].shape = .counter(center: center, number: number)
                number += 1
            }
        }
    }
}

/// 测量工具显示的数值，单位是图片像素。
public struct MeasureValue: Equatable, Sendable {
    /// 线的长度；量矩形时为 nil。
    public var length: Int?
    public var width: Int
    public var height: Int

    public init(length: Int?, width: Int, height: Int) {
        self.length = length
        self.width = width
        self.height = height
    }

    public static func line(from a: CGPoint, to b: CGPoint, scale: CGFloat) -> MeasureValue {
        let dx = abs(b.x - a.x) * scale, dy = abs(b.y - a.y) * scale
        return MeasureValue(length: Int(hypot(dx, dy).rounded()), width: Int(dx.rounded()), height: Int(dy.rounded()))
    }

    public static func rect(_ rect: CGRect, scale: CGFloat) -> MeasureValue {
        MeasureValue(length: nil, width: Int((rect.width * scale).rounded()), height: Int((rect.height * scale).rounded()))
    }
}
