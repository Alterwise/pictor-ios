import CoreGraphics

/// 截图时可以单击选中的一个窗口。frame 是屏内坐标。
public struct CapturableWindow: Equatable, Sendable {
    public var id: UInt32
    public var frame: CGRect

    public init(id: UInt32, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

/// 选区的八个控制点。
public enum SelectionHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

/// 鼠标落在选区的哪里。
public enum SelectionHit: Equatable, Sendable {
    case handle(SelectionHandle)
    case inside
}

/// 选区的几何计算。坐标都是屏内坐标（点，左上原点）。
public enum SelectionGeometry {
    /// 从按下的点拖到当前点围成的矩形，限在 bounds 里。
    public static func rect(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        let a = clamp(start, to: bounds)
        let b = clamp(end, to: bounds)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// 选区换成图片像素矩形：四条边分别乘倍数后四舍五入。
    public static func pixelRect(_ rect: CGRect, scale: CGFloat) -> CGRect {
        let minX = (rect.minX * scale).rounded(), maxX = (rect.maxX * scale).rounded()
        let minY = (rect.minY * scale).rounded(), maxY = (rect.maxY * scale).rounded()
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 鼠标下面最靠前的窗口。windows 要按从前到后排好。
    public static func window(at point: CGPoint, in windows: [CapturableWindow]) -> CapturableWindow? {
        windows.first(where: { $0.frame.contains(point) })
    }

    /// 窗口高亮框：窗口超出屏幕的部分裁掉。
    public static func highlight(for window: CapturableWindow, within bounds: CGRect) -> CGRect {
        window.frame.intersection(bounds)
    }

    /// 鼠标落在选区的控制点、里面，还是外面（nil）。角优先于边。
    public static func hit(_ point: CGPoint, on rect: CGRect, tolerance: CGFloat) -> SelectionHit? {
        let nearLeft = abs(point.x - rect.minX) <= tolerance
        let nearRight = abs(point.x - rect.maxX) <= tolerance
        let nearTop = abs(point.y - rect.minY) <= tolerance
        let nearBottom = abs(point.y - rect.maxY) <= tolerance
        let withinX = point.x >= rect.minX - tolerance && point.x <= rect.maxX + tolerance
        let withinY = point.y >= rect.minY - tolerance && point.y <= rect.maxY + tolerance
        if nearLeft && nearTop { return .handle(.topLeft) }
        if nearRight && nearTop { return .handle(.topRight) }
        if nearLeft && nearBottom { return .handle(.bottomLeft) }
        if nearRight && nearBottom { return .handle(.bottomRight) }
        if nearTop && withinX { return .handle(.top) }
        if nearBottom && withinX { return .handle(.bottom) }
        if nearLeft && withinY { return .handle(.left) }
        if nearRight && withinY { return .handle(.right) }
        if rect.contains(point) { return .inside }
        return nil
    }

    /// 拖动某个控制点：只动那一边（或那两边），拖过对边时矩形翻过来；限在 bounds 里。
    public static func resize(_ rect: CGRect, handle: SelectionHandle, to point: CGPoint, within bounds: CGRect) -> CGRect {
        let p = clamp(point, to: bounds)
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        switch handle {
        case .topLeft: minX = p.x; minY = p.y
        case .top: minY = p.y
        case .topRight: maxX = p.x; minY = p.y
        case .right: maxX = p.x
        case .bottomRight: maxX = p.x; maxY = p.y
        case .bottom: maxY = p.y
        case .bottomLeft: minX = p.x; maxY = p.y
        case .left: minX = p.x
        }
        return CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
    }

    /// 整个选区挪一段距离，不出 bounds。
    public static func move(_ rect: CGRect, by delta: CGVector, within bounds: CGRect) -> CGRect {
        var moved = rect.offsetBy(dx: delta.dx, dy: delta.dy)
        moved.origin.x = min(max(moved.minX, bounds.minX), bounds.maxX - moved.width)
        moved.origin.y = min(max(moved.minY, bounds.minY), bounds.maxY - moved.height)
        return moved
    }

    /// 预设尺寸框：pixelSize 是最终图片的像素，按屏幕倍数换成点，以鼠标为中心；
    /// 靠近屏幕边时推回屏内，比屏幕还大时裁到屏幕大小。
    public static func presetBox(pixelSize: CGSize, scale: CGFloat, centeredAt center: CGPoint, within bounds: CGRect) -> CGRect {
        let width = min(pixelSize.width / scale, bounds.width)
        let height = min(pixelSize.height / scale, bounds.height)
        let box = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        return move(box, by: .zero, within: bounds)
    }

    private static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
    }
}

/// 上次截图的区域，⌃X 用。
public struct LastRegion: Codable, Equatable, Sendable {
    public var displayID: UInt32
    public var rect: CGRect

    public init(displayID: UInt32, rect: CGRect) {
        self.displayID = displayID
        self.rect = rect
    }

    /// 在现在的屏幕排布里找回来；那块屏不在了返回 nil，屏变小了就裁到屏内。
    public func resolve(in layout: ScreenLayout) -> (display: Display, rect: CGRect)? {
        guard let display = layout.display(withID: displayID) else { return nil }
        let clipped = rect.intersection(display.localBounds)
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { return nil }
        return (display, clipped)
    }
}
