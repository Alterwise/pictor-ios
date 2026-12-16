import CoreGraphics
import PictorCore
import Testing

struct BeautifyLayoutTests {
    @Test func automaticJustAddsPadding() {
        let layout = BeautifyLayout.make(content: CGSize(width: 640, height: 480), padding: 20, ratio: .auto)
        #expect(layout.canvas == CGSize(width: 680, height: 520))
        #expect(layout.image == CGRect(x: 20, y: 20, width: 640, height: 480))
    }

    @Test func wideRatioGrowsTheShortSideAndCentersTheImage() {
        // 800×600 加 100 留白是 1000×800，比 16:9 窄：高 800，宽 800×16/9 = 1422.2，取 1423。
        let layout = BeautifyLayout.make(content: CGSize(width: 800, height: 600), padding: 100, ratio: .wide)
        #expect(layout.canvas == CGSize(width: 1423, height: 800))
        #expect(layout.image == CGRect(x: 312, y: 100, width: 800, height: 600))
    }

    @Test func squareRatio() {
        let layout = BeautifyLayout.make(content: CGSize(width: 1200, height: 500), padding: 40, ratio: .square)
        #expect(layout.canvas == CGSize(width: 1280, height: 1280))
        #expect(layout.image == CGRect(x: 40, y: 390, width: 1200, height: 500))
    }

    @Test func exactRatioNeedsNoExtraSpace() {
        let layout = BeautifyLayout.make(content: CGSize(width: 400, height: 300), padding: 0, ratio: .standard)
        #expect(layout.canvas == CGSize(width: 400, height: 300))
        #expect(layout.image == CGRect(x: 0, y: 0, width: 400, height: 300))
    }

    @Test func paddingIsClampedTo200() {
        let layout = BeautifyLayout.make(content: CGSize(width: 100, height: 100), padding: 500, ratio: .auto)
        #expect(layout.canvas == CGSize(width: 500, height: 500))
    }
}

struct DeviceFrameLayoutTests {
    @Test func macWindowAddsATitleBar() {
        let layout = DeviceFrameLayout.make(.macWindow, content: CGSize(width: 1000, height: 600), scale: 2)
        #expect(layout.size == CGSize(width: 1000, height: 656))
        #expect(layout.screen == CGRect(x: 0, y: 56, width: 1000, height: 600))
    }

    @Test func browserAddsTitleAndAddressBars() {
        let layout = DeviceFrameLayout.make(.browser, content: CGSize(width: 1000, height: 600), scale: 2)
        #expect(layout.size == CGSize(width: 1000, height: 728))
        #expect(layout.screen == CGRect(x: 0, y: 128, width: 1000, height: 600))
    }

    @Test func laptopHasBezelsAndAWiderBase() {
        // 边框 1000×3% = 30，顶边 45；屏幕外框 1060×675；底座高 1060×4.5% ≈ 48，宽 1060×1.14 ≈ 1208。
        let layout = DeviceFrameLayout.make(.laptop, content: CGSize(width: 1000, height: 600), scale: 2)
        #expect(layout.size == CGSize(width: 1208, height: 723))
        #expect(layout.screen == CGRect(x: 104, y: 45, width: 1000, height: 600))
    }

    @Test func phoneHasEvenBezels() {
        let layout = DeviceFrameLayout.make(.phone, content: CGSize(width: 600, height: 1200), scale: 2)
        #expect(layout.size == CGSize(width: 660, height: 1260))
        #expect(layout.screen == CGRect(x: 30, y: 30, width: 600, height: 1200))
    }
}

struct PixelDiffTests {
    private func buffer(_ width: Int, _ height: Int, _ pixels: [[UInt8]]) -> PixelBuffer {
        PixelBuffer(width: width, height: height, bytes: pixels.flatMap { $0 })
    }

    private let white: [UInt8] = [255, 255, 255, 255]
    private let red: [UInt8] = [255, 0, 0, 255]

    @Test func oneDifferentPixelOutOfFour() {
        let a = buffer(2, 2, [white, white, white, white])
        let b = buffer(2, 2, [white, red, white, white])
        let result = PixelDiff.compare(a, b)
        #expect(result.width == 2 && result.height == 2)
        #expect(result.mask == [false, true, false, false])
        #expect(result.differing == 1)
        #expect(result.ratio == 0.25)
    }

    @Test func smallChangesWithinToleranceDoNotCount() {
        let a = buffer(1, 1, [[100, 100, 100, 255]])
        let b = buffer(1, 1, [[105, 97, 100, 255]])
        #expect(PixelDiff.compare(a, b, tolerance: 8).differing == 0)
        #expect(PixelDiff.compare(a, b, tolerance: 2).differing == 1)
    }

    @Test func differentSizesAlignTopLeft() {
        // a 是 2×2，b 是 3×1：合起来 3×2。只在一张图里有的像素算不同，两张都没有的不算。
        let a = buffer(2, 2, [white, white, white, white])
        let b = buffer(3, 1, [white, red, white])
        let result = PixelDiff.compare(a, b)
        #expect(result.width == 3 && result.height == 2)
        #expect(result.mask == [false, true, true,
                                true, true, false])
        #expect(result.differing == 4)
        #expect(result.ratio == 4.0 / 6.0)
    }
}
