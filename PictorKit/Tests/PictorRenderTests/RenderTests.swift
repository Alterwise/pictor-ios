import CoreGraphics
import Foundation
import PictorCore
import Testing
@testable import PictorRender

/// 共用渲染的对外行为：导出的像素大小、标注真的画进像素、打码改掉原像素、文字有大小、裁剪后画布变小。
@MainActor
struct RenderTests {
    /// 宽 w、高 h 像素的纯色图。
    private func solid(_ w: Int, _ h: Int, gray: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// 读 (x, y) 像素的 RGBA（左上原点）。
    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return data
    }

    @Test func exportKeepsPixelSize() {
        let model = CanvasModel(baseImage: solid(300, 200, gray: 1), scale: 3)
        #expect(model.document.canvasSize == CGSize(width: 100, height: 200.0 / 3))
        let out = CanvasExporter.image(of: model, includeMeasure: false)!
        #expect(out.width == 300)
        #expect(out.height == 200)
    }

    @Test func filledRectangleIsDrawnAtItsPlace() {
        let model = CanvasModel(baseImage: solid(200, 100, gray: 1), scale: 2)
        _ = model.document.add(.rectangle(CGRect(x: 10, y: 10, width: 20, height: 10)),
                               style: AnnotationStyle(color: .red, lineWidth: 3, fontSize: 16, filled: true))
        let out = CanvasExporter.image(of: model, includeMeasure: false)!
        // 画布 (20, 15) 点 = 像素 (40, 30)，在方框里，是红的；像素 (100, 30) 在外面，还是白的。
        let inside = pixel(out, 40, 30), outside = pixel(out, 100, 30)
        #expect(inside[0] > 240 && inside[1] < 90 && inside[2] < 90)
        #expect(outside == [255, 255, 255, 255])
    }

    @Test func mosaicChangesOriginalPixels() {
        // 左半黑、右半白，交界处打马赛克后不再是原来的纯黑纯白。
        let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 29, height: 64))
        let model = CanvasModel(baseImage: ctx.makeImage()!, scale: 1)
        _ = model.document.add(.mosaic(CGRect(x: 0, y: 0, width: 64, height: 64)), style: AnnotationTool.mosaic.defaultStyle)
        let out = CanvasExporter.image(of: model, includeMeasure: false)!
        let probes = (20..<40).map { pixel(out, $0, 32)[0] }
        #expect(probes != (20..<40).map { $0 < 29 ? UInt8(0) : UInt8(255) })
    }

    @Test func textHasSizeAndGrowsWithFont() {
        let small = AnnotationRenderer.textSize("Pictor", style: AnnotationStyle(color: .red, lineWidth: 3, fontSize: 12))
        let big = AnnotationRenderer.textSize("Pictor", style: AnnotationStyle(color: .red, lineWidth: 3, fontSize: 24))
        #expect(small.width > 10 && small.height > 10)
        #expect(big.width > small.width * 1.6)
        let twoLines = AnnotationRenderer.textSize("Pictor\nPictor", style: AnnotationStyle(color: .red, lineWidth: 3, fontSize: 12))
        #expect(twoLines.height > small.height * 1.6)
    }

    @Test func cropShrinksExport() {
        let model = CanvasModel(baseImage: solid(200, 100, gray: 0.5), scale: 2)
        model.document.crop(to: CGRect(x: 10, y: 5, width: 40, height: 20))
        let out = CanvasExporter.image(of: model, includeMeasure: false)!
        #expect(out.width == 80)
        #expect(out.height == 40)
    }

    @Test func controllerCreatesArrowFromDrag() {
        final class Store: AnnotationStyleStore {
            func style(for tool: AnnotationTool) -> AnnotationStyle { tool.defaultStyle }
            func setStyle(_ style: AnnotationStyle, for tool: AnnotationTool) {}
        }
        let store = Store()
        let model = CanvasModel(baseImage: solid(200, 200, gray: 1), scale: 1)
        let controller = CanvasController(model: model, settings: store)
        controller.tool = .arrow
        _ = controller.mouseDown(at: CGPoint(x: 10, y: 10), clickCount: 1, shift: false)
        controller.mouseDragged(to: CGPoint(x: 60, y: 40), shift: false)
        controller.mouseUp(at: CGPoint(x: 60, y: 40), shift: false)
        // 终点是最后一次拖到的位置（和 Mac 版一样）。
        #expect(model.document.items.map(\.shape) == [.arrow(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 60, y: 40))])
        controller.undo()
        #expect(model.document.items.isEmpty)
    }
}
