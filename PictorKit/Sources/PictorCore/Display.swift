import CoreGraphics

/// 一块屏。frame 是 AppKit 的全局坐标（点，主屏左下角是原点，y 向上），scale 是每点几个像素。
public struct Display: Equatable, Sendable {
    public var id: UInt32
    public var frame: CGRect
    public var scale: CGFloat

    public init(id: UInt32, frame: CGRect, scale: CGFloat) {
        self.id = id
        self.frame = frame
        self.scale = scale
    }

    /// 这块屏在自己坐标里的范围（左上原点）。
    public var localBounds: CGRect { CGRect(origin: .zero, size: frame.size) }
}

/// 所有屏的排布，负责在三种坐标之间换算：
/// - AppKit 全局坐标：主屏左下角是原点，y 向上（NSScreen.frame 用的）；
/// - 全局左上坐标：主屏左上角是原点，y 向下（CGWindowList、ScreenCaptureKit 用的）；
/// - 屏内坐标：某块屏的左上角是原点，y 向下（遮罩视图、裁图用的）。
public struct ScreenLayout: Equatable, Sendable {
    public var displays: [Display]

    public init(displays: [Display]) {
        self.displays = displays
    }

    /// 主屏（AppKit 坐标原点所在那块）的高度，两种全局坐标靠它互换。
    public var primaryHeight: CGFloat {
        (displays.first(where: { $0.frame.origin == .zero }) ?? displays.first)?.frame.height ?? 0
    }

    public func display(withID id: UInt32) -> Display? {
        displays.first(where: { $0.id == id })
    }

    /// 这块屏在全局左上坐标里的位置。
    public func topLeftFrame(of display: Display) -> CGRect {
        CGRect(x: display.frame.minX, y: primaryHeight - display.frame.maxY,
               width: display.frame.width, height: display.frame.height)
    }

    /// 全局左上坐标的矩形换成某块屏的屏内坐标。
    public func localRect(fromGlobalTopLeft rect: CGRect, on display: Display) -> CGRect {
        let origin = topLeftFrame(of: display).origin
        return rect.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    /// 全局左上坐标的点在哪块屏上。
    public func display(atGlobalTopLeft point: CGPoint) -> Display? {
        displays.first(where: { topLeftFrame(of: $0).contains(point) })
    }

    /// AppKit 全局坐标的点在哪块屏上。
    public func display(atAppKit point: CGPoint) -> Display? {
        displays.first(where: { $0.frame.contains(point) })
    }

    /// AppKit 全局坐标的点换成某块屏的屏内坐标。
    public func localPoint(fromAppKit point: CGPoint, on display: Display) -> CGPoint {
        CGPoint(x: point.x - display.frame.minX, y: display.frame.maxY - point.y)
    }
}
