import CoreGraphics

/// 截图工具条放在哪：默认在选区下面靠右对齐；下面放不下放上面；上下都放不下放在选区里面右下角。
/// 坐标是屏内坐标（左上原点）。
public enum ToolbarPlacement {
    public static func frame(size: CGSize, selection: CGRect, within bounds: CGRect, gap: CGFloat) -> CGRect {
        var origin: CGPoint
        if selection.maxY + gap + size.height <= bounds.maxY {
            origin = CGPoint(x: selection.maxX - size.width, y: selection.maxY + gap)
        } else if selection.minY - gap - size.height >= bounds.minY {
            origin = CGPoint(x: selection.maxX - size.width, y: selection.minY - gap - size.height)
        } else {
            origin = CGPoint(x: selection.maxX - gap - size.width,
                             y: max(selection.maxY - gap - size.height, bounds.minY))
        }
        origin.x = min(max(origin.x, bounds.minX), bounds.maxX - size.width)
        return CGRect(origin: origin, size: size)
    }
}
