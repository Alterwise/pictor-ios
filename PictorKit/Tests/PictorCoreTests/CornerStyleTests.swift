import CoreGraphics
import Foundation
import PictorCore
import Testing

/// 画一张 w×h 的图：整块先透明，再按需要画东西。像素格式 BGRA、预乘。
private func makeImage(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
    draw(ctx)
    return ctx.makeImage()!
}

/// 读出 (x, y) 这个像素（左上原点）的 RGBA。
private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
    var bytes = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]), Int(bytes[3]))
}

/// 一扇「窗口」：圆角矩形，上半红（标题栏）、下半蓝，圆角外透明。
private func roundedWindow(width: Int = 200, height: Int = 120, radius: CGFloat = 20) -> CGImage {
    makeImage(width: width, height: height) { ctx in
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))  // 下半（CG 原点在左下）
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))  // 上半
    }
}

struct CornerStyleTests {
    @Test func defaultKeepsTodaysLook() {
        // 原样：窗口截图保留窗口自己的圆角，区域截图是直角，什么都不改。
        #expect(CornerStyle.default == .original)
        #expect(CornerStyle.original.action(for: .window) == .none)
        #expect(CornerStyle.original.action(for: .area) == .none)
        #expect(CornerStyle.original.action(for: .reedit) == .none)
    }

    @Test func squareOnlyTouchesWindowCaptures() {
        #expect(CornerStyle.square.action(for: .window) == .squareWindow)
        #expect(CornerStyle.square.action(for: .area) == .none)
        #expect(CornerStyle.square.action(for: .reedit) == .none)
    }

    @Test func roundedOnlyTouchesAreaCaptures() {
        // 窗口截图本来就是圆角；重新编辑的图第一次截下来时已经按设置处理过，不再处理一遍。
        #expect(CornerStyle.rounded.action(for: .area) == .round)
        #expect(CornerStyle.rounded.action(for: .window) == .none)
        #expect(CornerStyle.rounded.action(for: .reedit) == .none)
    }

    @Test func storedValuesAreStable() {
        #expect(CornerStyle.allCases.map(\.rawValue) == ["original", "square", "rounded"])
        #expect(CornerStyle(stored: "square") == .square)
        #expect(CornerStyle(stored: nil) == .original)
        #expect(CornerStyle(stored: "something-else") == .original)
    }

    @Test func squaringFillsTheTransparentCornersWithTheNearbyColor() {
        let window = roundedWindow()
        #expect(pixel(window, 0, 0).a == 0)
        let squared = CornerShaping.squaredWindow(window)
        #expect(squared?.width == 200 && squared?.height == 120)
        guard let squared else { return }
        // 四个角都不透明了，颜色跟着角上那一块：上面两个角红，下面两个角蓝。
        let topLeft = pixel(squared, 0, 0), topRight = pixel(squared, 199, 0)
        let bottomLeft = pixel(squared, 0, 119), bottomRight = pixel(squared, 199, 119)
        for p in [topLeft, topRight, bottomLeft, bottomRight] { #expect(p.a == 255) }
        #expect(topLeft.r > 240 && topLeft.b < 15)
        #expect(topRight.r > 240 && topRight.b < 15)
        #expect(bottomLeft.b > 240 && bottomLeft.r < 15)
        #expect(bottomRight.b > 240 && bottomRight.r < 15)
        // 中间不动
        #expect(pixel(squared, 100, 30) == pixel(window, 100, 30))
        #expect(pixel(squared, 100, 90) == pixel(window, 100, 90))
    }

    @Test func squaringLeavesAnOpaqueImageAlone() {
        let opaque = makeImage(width: 50, height: 40) { ctx in
            ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 50, height: 40))
        }
        guard let squared = CornerShaping.squaredWindow(opaque) else { Issue.record("no image"); return }
        #expect(pixel(squared, 0, 0) == pixel(opaque, 0, 0))
        #expect(pixel(squared, 25, 20) == pixel(opaque, 25, 20))
    }

    @Test func roundingCutsTheCornersOnly() {
        let square = makeImage(width: 200, height: 120) { ctx in
            ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        }
        let rounded = CornerShaping.rounded(square, radius: 24)
        #expect(rounded?.width == 200 && rounded?.height == 120)
        guard let rounded else { return }
        for (x, y) in [(0, 0), (199, 0), (0, 119), (199, 119), (3, 3)] { #expect(pixel(rounded, x, y).a == 0) }
        // 边的中间、正中都还在
        for (x, y) in [(100, 0), (0, 60), (199, 60), (100, 119), (100, 60)] { #expect(pixel(rounded, x, y).a == 255) }
    }

    @Test func roundingRadiusFollowsThePixelScale() {
        #expect(CornerShaping.roundedRadius(scale: 2) == CornerShaping.roundedRadiusPoints * 2)
        #expect(CornerShaping.roundedRadius(scale: 1) == CornerShaping.roundedRadiusPoints)
    }

    @Test func squaredWindowGoesBackOntoItsShadow() {
        // 带阴影的窗口截图：先拿不带阴影的窗口补成直角，再盖回带阴影那张图里窗口的位置。
        let shadow = makeImage(width: 260, height: 200) { ctx in
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.3))
            ctx.fill(CGRect(x: 0, y: 0, width: 260, height: 200))
        }
        let window = CornerShaping.squaredWindow(roundedWindow())!
        let combined = CornerShaping.overlay(window, on: shadow, at: CGPoint(x: 30, y: 20))
        #expect(combined?.width == 260 && combined?.height == 200)
        guard let combined else { return }
        // 窗口左上角（30, 20）是窗口的红色、不透明；窗口外面还是阴影。
        let corner = pixel(combined, 30, 20)
        #expect(corner.a == 255 && corner.r > 240)
        #expect(pixel(combined, 5, 5).a < 255)
    }
}
