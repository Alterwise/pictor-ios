import CoreGraphics
import Foundation

/// 一张截图从哪来：框选的区域（含整屏、上次区域、预设尺寸、快速截图、长截图）、点选的窗口、重新编辑的图。
public enum ShotSource: Equatable, Sendable {
    case area
    case window
    case reedit
}

/// 截图的边角（设置 › 截图）。
/// - 原样（默认，和以前一样）：窗口截图保留窗口自己的圆角，区域截图是直角。
/// - 直角：窗口截图的圆角补成直角。
/// - 圆角：区域截图也切成圆角（半径固定 12 点）。
/// 复制、保存、钉图、美化都用处理过的图；重新编辑的图第一次截下来时已经处理过，不再处理。
public enum CornerStyle: String, CaseIterable, Sendable {
    case original
    case square
    case rounded

    public static let `default`: CornerStyle = .original

    /// 从设置里存的字符串读回来，认不出就用默认。
    public init(stored: String?) {
        self = stored.flatMap(CornerStyle.init(rawValue:)) ?? .default
    }

    public enum Action: Equatable, Sendable {
        case none
        /// 窗口截图的四个透明圆角用角上的颜色补满。
        case squareWindow
        /// 切成圆角，圆角外透明。
        case round
    }

    public func action(for source: ShotSource) -> Action {
        switch (self, source) {
        case (.square, .window): return .squareWindow
        case (.rounded, .area): return .round
        default: return .none
        }
    }
}

/// 截图边角的图片处理。坐标都是像素，左上原点。
public enum CornerShaping {
    /// 「圆角」时区域截图的圆角半径（点），和美化默认的圆角差不多。
    public static let roundedRadiusPoints: CGFloat = 12

    public static func roundedRadius(scale: CGFloat) -> CGFloat {
        roundedRadiusPoints * scale
    }

    /// 窗口截图（不带阴影的那张）补成直角：四个角各自沿对角线往里找第一个不透明的像素，
    /// 用它的颜色把角上那一块垫满，再把原图盖上去。圆角边上半透明的像素自然和垫的颜色混好；不透明的像素不变。
    public static func squaredWindow(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 2, height > 2, let pixels = bgra(image) else { return nil }
        func at(_ x: Int, _ y: Int) -> (b: UInt8, g: UInt8, r: UInt8, a: UInt8) {
            let i = (y * width + x) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
        }
        let reach = min(width, height) / 2
        // 四个角：起点和往里走的方向（左上原点）
        let corners = [(0, 0, 1, 1), (width - 1, 0, -1, 1), (0, height - 1, 1, -1), (width - 1, height - 1, -1, -1)]
        var fills: [(CGRect, CGColor)] = []
        for (cx, cy, sx, sy) in corners {
            guard at(cx, cy).a < 255 else { continue }
            var found: (Int, (b: UInt8, g: UInt8, r: UInt8, a: UInt8))?
            for k in 1..<reach {
                let p = at(cx + k * sx, cy + k * sy)
                if p.a == 255 { found = (k, p); break }
            }
            guard let (inset, color) = found else { continue }
            // 圆在对角线上往里缩 r(1 - 1/√2) ≈ 0.29r，所以半径大约是 inset / 0.29；多垫两个像素。
            let box = min(reach, Int((CGFloat(inset) / 0.29).rounded(.up)) + 2)
            let left = sx > 0 ? 0 : width - box
            let top = sy > 0 ? 0 : height - box
            // 换成 CGContext 的左下原点
            let rect = CGRect(x: left, y: height - top - box, width: box, height: box)
            let cgColor = CGColor(srgbRed: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
            fills.append((rect, cgColor))
        }
        guard !fills.isEmpty else { return image }
        guard let ctx = context(width: width, height: height) else { return nil }
        for (rect, color) in fills {
            ctx.setFillColor(color)
            ctx.fill(rect)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// 切成圆角，圆角外透明。
    public static func rounded(_ image: CGImage, radius: CGFloat) -> CGImage? {
        let width = image.width, height = image.height
        guard let ctx = context(width: width, height: height) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let r = max(0, min(radius, CGFloat(min(width, height)) / 2))
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.clip()
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    /// 把 top 盖到 base 上，top 的左上角放在 origin（像素，左上原点）。用来把补成直角的窗口放回带阴影那张图里。
    public static func overlay(_ top: CGImage, on base: CGImage, at origin: CGPoint) -> CGImage? {
        let width = base.width, height = base.height
        guard let ctx = context(width: width, height: height) else { return nil }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(top, in: CGRect(x: origin.x, y: CGFloat(height) - origin.y - CGFloat(top.height),
                                 width: CGFloat(top.width), height: CGFloat(top.height)))
        return ctx.makeImage()
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        ctx?.clear(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    /// 读成 BGRA（预乘）字节，第 0 行是最上面一行。
    private static func bgra(_ image: CGImage) -> [UInt8]? {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }
}
