import PictorCore
import PictorRender
import SwiftUI
import UIKit

extension ColorFormat {
    /// 取色复制哪种格式，存在 UserDefaults（和 Mac 一样默认 HEX）。
    static var current: ColorFormat {
        get { ColorFormat(rawValue: UserDefaults.standard.string(forKey: "colorFormat") ?? "") ?? .hex }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "colorFormat") }
    }

    var title: String { rawValue.uppercased() }
}

/// 取色吸管：手指按住，放大镜跟着手指显示周围的像素；松手复制中间那个像素的颜色。
/// 颜色从当前画面（底图 + 标注，不含测量）里取，和最后导出的图一致。
@MainActor
final class Eyedropper {
    let pixels: PixelBuffer
    /// 每个画布点是几个像素。
    let scale: CGFloat
    /// 手指现在在哪（画布里的点）；没按着是 nil。
    var point: CGPoint?

    init?(image: CGImage, scale: CGFloat) {
        guard let pixels = PixelReader.pixels(image) else { return nil }
        self.pixels = pixels
        self.scale = scale
    }

    func pixel(at p: CGPoint) -> (x: Int, y: Int) {
        (min(max(0, Int(p.x * scale)), pixels.width - 1), min(max(0, Int(p.y * scale)), pixels.height - 1))
    }

    var color: RGB8? {
        guard let point else { return nil }
        let p = pixel(at: point)
        return pixels.color(x: p.x, y: p.y)
    }

    /// 放大镜：在手指上方画一个圆，里面是周围 11 × 11 个像素放大，中间那格描边，下面写颜色值。
    func drawLoupe(at finger: CGPoint, in bounds: CGRect, ctx: CGContext) {
        guard let point, let color else { return }
        let center = pixel(at: point)
        let cells = 11, cell: CGFloat = 10
        let side = CGFloat(cells) * cell
        let radius = side / 2
        // 放在手指上方，太靠上就放到下面，左右不出界。
        var loupe = CGPoint(x: finger.x, y: finger.y - radius - 56)
        if loupe.y - radius < bounds.minY + 4 { loupe.y = finger.y + radius + 56 }
        loupe.x = min(max(loupe.x, bounds.minX + radius + 4), bounds.maxX - radius - 4)
        let box = CGRect(x: loupe.x - radius, y: loupe.y - radius, width: side, height: side)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 12, color: UIColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillEllipse(in: box.insetBy(dx: -3, dy: -3))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addEllipse(in: box)
        ctx.clip()
        for row in 0..<cells {
            for column in 0..<cells {
                let c = pixels.color(x: center.x + column - cells / 2, y: center.y + row - cells / 2) ?? RGB8(r: 0, g: 0, b: 0)
                ctx.setFillColor(CGColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1))
                ctx.fill(CGRect(x: box.minX + CGFloat(column) * cell, y: box.minY + CGFloat(row) * cell, width: cell, height: cell))
            }
        }
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.12).cgColor)
        ctx.setLineWidth(0.5)
        for i in 1..<cells {
            let o = CGFloat(i) * cell
            ctx.strokeLineSegments(between: [CGPoint(x: box.minX + o, y: box.minY), CGPoint(x: box.minX + o, y: box.maxY),
                                             CGPoint(x: box.minX, y: box.minY + o), CGPoint(x: box.maxX, y: box.minY + o)])
        }
        let middle = CGRect(x: box.minX + CGFloat(cells / 2) * cell, y: box.minY + CGFloat(cells / 2) * cell, width: cell, height: cell)
        let light = (color.r * 299 + color.g * 587 + color.b * 114) / 1000 > 140
        ctx.setStrokeColor((light ? UIColor.black : UIColor.white).cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(middle.insetBy(dx: -0.75, dy: -0.75))
        ctx.restoreGState()
        // 颜色值的小标签。
        let label = ColorFormat.current.string(color) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
                                                    .foregroundColor: UIColor.white]
        let size = label.size(withAttributes: attrs)
        let tag = CGRect(x: loupe.x - size.width / 2 - 8, y: box.maxY + 6, width: size.width + 16, height: size.height + 6)
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.75).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: tag, cornerRadius: tag.height / 2).cgPath)
        ctx.fillPath()
        UIGraphicsPushContext(ctx)
        label.draw(at: CGPoint(x: tag.minX + 8, y: tag.minY + 3), withAttributes: attrs)
        UIGraphicsPopContext()
    }
}
