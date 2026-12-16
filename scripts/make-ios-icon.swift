// 生成 iOS 版的 App 图标（1024×1024，铺满不留透明边，系统自己切圆角）：
// 和 Mac 版同一个图案，深靛蓝底上一个取景框的四个角，中间一颗珊瑚色的四角星。
// 用法：swift ios/scripts/make-ios-icon.swift ios/Pictor/Assets.xcassets/AppIcon.appiconset/icon-1024.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let n = 1024
let s = CGFloat(n)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
let gradient = CGGradient(colorsSpace: space, colors: [color(0.20, 0.22, 0.48), color(0.09, 0.10, 0.26)] as CFArray, locations: nil)!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])

// 取景框四个角
let inset = s * 0.2, arm = s * 0.17, width = s * 0.055
ctx.setStrokeColor(color(0.95, 0.93, 0.88))
ctx.setLineWidth(width)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
for (x, y, dx, dy) in [(inset, inset, 1.0, 1.0), (s - inset, inset, -1.0, 1.0), (inset, s - inset, 1.0, -1.0), (s - inset, s - inset, -1.0, -1.0)] {
    ctx.move(to: CGPoint(x: x, y: y + dy * arm))
    ctx.addLine(to: CGPoint(x: x, y: y))
    ctx.addLine(to: CGPoint(x: x + dx * arm, y: y))
    ctx.strokePath()
}

// 中间的四角星，带一圈淡光
let center = CGPoint(x: s / 2, y: s / 2)
func star(outer: CGFloat, inner: CGFloat) -> CGPath {
    let path = CGMutablePath()
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4 + .pi / 2
        let r = i % 2 == 0 ? outer : inner
        let p = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}
ctx.setFillColor(color(1.0, 0.62, 0.45, 0.35))
ctx.addPath(star(outer: s * 0.2, inner: s * 0.07))
ctx.fillPath()
ctx.setFillColor(color(1.0, 0.47, 0.38))
ctx.addPath(star(outer: s * 0.16, inner: s * 0.05))
ctx.fillPath()

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
