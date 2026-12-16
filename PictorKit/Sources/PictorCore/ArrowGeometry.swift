import CoreGraphics
import Foundation

/// 渐粗箭头的形状：尾巴细，越靠近头越粗，接上一个两翼略往后掠的三角头，整体是一个填充的轮廓（不是等宽线条）。
/// 所有尺寸都由粗细 w 按比例算出来，调粗细就是整根箭头一起放大缩小。
///
/// - 头长 = 4.8w + 6，头宽 = 0.9 × 头长；颈宽（线身最粗处、接头的地方）= 0.36 × 头宽；尾宽 = 0.35w + 0.5。
/// - 沿箭头方向：尾在 0，两翼尖在「全长 − 头长」，颈在「全长 − 0.8 × 头长」，尖在全长。线身从尾宽线性加粗到颈宽。
/// - 箭头短时，头长最多占全长一半：头长、头宽、颈宽、尾宽按同一比例缩小（尾宽不小于 0.5），比例不变、不会翻过来。
public struct ArrowGeometry: Equatable, Sendable {
    /// 工具条上的 5 档粗细。
    public static let levels: [CGFloat] = [2, 3, 4, 6, 8]
    /// 颈到尖的距离占头长的比例（两翼尖在头长处，颈更靠前，所以两翼往后掠）。
    public static let neckRatio: CGFloat = 0.8
    /// 头最多占全长的比例。
    public static let maxHeadShare: CGFloat = 0.5

    public let from: CGPoint
    public let to: CGPoint
    public let length: CGFloat
    public let headLength: CGFloat
    public let headWidth: CGFloat
    public let neckWidth: CGFloat
    public let tailWidth: CGFloat

    public init(from: CGPoint, to: CGPoint, lineWidth: CGFloat) {
        self.from = from
        self.to = to
        length = hypot(to.x - from.x, to.y - from.y)
        let w = max(0.5, lineWidth)
        var head = 4.8 * w + 6
        var width = 0.9 * head
        var neck = 0.36 * width
        var tail = 0.35 * w + 0.5
        if length > 0, head > length * Self.maxHeadShare {
            let scale = length * Self.maxHeadShare / head
            head *= scale
            width *= scale
            neck *= scale
            tail = max(0.5, tail * scale)
        }
        headLength = head
        headWidth = width
        neckWidth = neck
        tailWidth = tail
    }

    /// 离起点 along 处整根箭头有多宽（线身加上头）。
    public func width(at along: CGFloat) -> CGFloat {
        guard length > 0, along >= 0, along <= length else { return 0 }
        let neckAt = length - headLength * Self.neckRatio
        let shaft = neckAt > 0 ? tailWidth + (neckWidth - tailWidth) * min(1, along / neckAt) : neckWidth
        let barbAt = length - headLength
        guard along >= barbAt else { return shaft }
        let head = headWidth * (length - along) / headLength
        return max(along <= neckAt ? shaft : 0, head)
    }

    /// 轮廓：尖 → 右翼 → 右颈 → 右尾 → 左尾 → 左颈 → 左翼（「右」是顺着箭头方向的右手边）。长度为 0 时为空。
    public var outline: [CGPoint] {
        guard length > 0 else { return [] }
        let ux = (to.x - from.x) / length, uy = (to.y - from.y) / length
        // 顺着箭头方向的左手边：(-uy, ux)
        func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: from.x + ux * along - uy * across, y: from.y + uy * along + ux * across)
        }
        let barb = length - headLength, neck = length - headLength * Self.neckRatio
        return [
            point(length, 0),
            point(barb, -headWidth / 2), point(neck, -neckWidth / 2), point(0, -tailWidth / 2),
            point(0, tailWidth / 2), point(neck, neckWidth / 2), point(barb, headWidth / 2),
        ]
    }

    /// 整根箭头占的范围。
    public var bounds: CGRect {
        let points = outline
        guard let first = points.first else { return CGRect(origin: from, size: .zero) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 点在轮廓里，或者离轮廓的边不超过 tolerance。
    public func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        let points = outline
        guard points.count >= 3 else { return false }
        var inside = false
        var j = points.count - 1
        for i in points.indices {
            let a = points[i], b = points[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        if inside { return true }
        guard tolerance > 0 else { return false }
        for i in points.indices where Self.distance(p, points[i], points[(i + 1) % points.count]) <= tolerance { return true }
        return false
    }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
