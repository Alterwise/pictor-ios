import CoreGraphics
import CoreText
import Foundation
import PictorCore

/// Mac 和 iOS 共用的颜色：只包一层 CGColor，不碰 AppKit / UIKit。
public struct RColor {
    public let cgColor: CGColor

    public init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        cgColor = CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    public init(_ c: RGBA) { self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a) }

    public func withAlphaComponent(_ alpha: CGFloat) -> RColor {
        let c = cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?
            .components ?? [0, 0, 0, 1]
        return RColor(srgbRed: c[0], green: c.count > 2 ? c[1] : c[0], blue: c.count > 2 ? c[2] : c[0], alpha: alpha)
    }

    public static let white = RColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    public static let black = RColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    /// 选中框、控制点的强调色（系统蓝）。
    public static let accent = RColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
}

/// 用 CoreText 排一段文字（可多行）：量大小、在左上原点、y 向下的坐标里正着画。
public struct RText {
    public enum Weight { case regular, medium, semibold, bold }

    private let framesetter: CTFramesetter
    public let size: CGSize

    public init(_ string: String, fontSize: CGFloat, weight: Weight, color: CGColor) {
        let font = RText.font(size: fontSize, weight: weight)
        let attributed = NSAttributedString(string: string, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ])
        framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(), nil, CGSize(width: 10_000, height: 10_000), nil)
        size = CGSize(width: ceil(fit.width), height: ceil(fit.height))
    }

    public func draw(at origin: CGPoint, in ctx: CGContext) {
        guard size.width > 0, size.height > 0 else { return }
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: origin.x, y: origin.y + size.height)
        ctx.scaleBy(x: 1, y: -1)
        let path = CGPath(rect: CGRect(origin: .zero, size: CGSize(width: size.width + 1, height: size.height)),
                          transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(), path, nil), ctx)
        ctx.restoreGState()
    }

    static func font(size: CGFloat, weight: Weight) -> CTFont {
        let w: CGFloat
        switch weight {
        case .regular: w = 0
        case .medium: w = 0.23
        case .semibold: w = 0.3
        case .bold: w = 0.4
        }
        let base = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let traits = [kCTFontWeightTrait: w] as CFDictionary
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }
}
