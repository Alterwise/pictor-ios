import CoreGraphics
import Testing
@testable import PictorCore

/// 选区和坐标：屏幕排布换算、拖动成框、像素换算、窗口命中、调整大小、预设尺寸框、上次区域。
/// 本机常见排布：主屏 2560×1080 点（两倍像素），副屏 1920×1080 点放在主屏左边（AppKit x 为负）。
struct SelectionGeometryTests {
    let main = Display(id: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1080), scale: 2)
    let left = Display(id: 2, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), scale: 2)
    /// 一块比主屏高的竖屏放在右边，底边对齐。
    let tall = Display(id: 3, frame: CGRect(x: 2560, y: 0, width: 1080, height: 1920), scale: 1)

    var layout: ScreenLayout { ScreenLayout(displays: [main, left, tall]) }

    // MARK: 坐标换算

    @Test func globalTopLeftOriginComesFromThePrimaryDisplayHeight() {
        #expect(layout.primaryHeight == 1080)
        // 竖屏比主屏高 840 点，它的顶边在全局左上坐标里是 -840。
        #expect(layout.topLeftFrame(of: tall) == CGRect(x: 2560, y: -840, width: 1080, height: 1920))
        #expect(layout.topLeftFrame(of: left) == CGRect(x: -1920, y: 0, width: 1920, height: 1080))
    }

    @Test func windowFramesConvertToDisplayLocalCoordinates() {
        // 一个窗口在副屏上，全局左上坐标 (-1800, 100)。
        let local = layout.localRect(fromGlobalTopLeft: CGRect(x: -1800, y: 100, width: 800, height: 600), on: left)
        #expect(local == CGRect(x: 120, y: 100, width: 800, height: 600))
        let onTall = layout.localRect(fromGlobalTopLeft: CGRect(x: 2600, y: -800, width: 100, height: 100), on: tall)
        #expect(onTall == CGRect(x: 40, y: 40, width: 100, height: 100))
    }

    @Test func displayUnderAGlobalTopLeftPoint() {
        #expect(layout.display(atGlobalTopLeft: CGPoint(x: -10, y: 500))?.id == 2)
        #expect(layout.display(atGlobalTopLeft: CGPoint(x: 10, y: 500))?.id == 1)
        #expect(layout.display(atGlobalTopLeft: CGPoint(x: 3000, y: -500))?.id == 3)
        #expect(layout.display(atGlobalTopLeft: CGPoint(x: 10, y: -500)) == nil)
    }

    // MARK: 拖动成框

    @Test func dragInAnyDirectionGivesTheSameRect() {
        let bounds = CGRect(x: 0, y: 0, width: 2560, height: 1080)
        let a = SelectionGeometry.rect(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 400, y: 260), within: bounds)
        let b = SelectionGeometry.rect(from: CGPoint(x: 400, y: 260), to: CGPoint(x: 100, y: 200), within: bounds)
        #expect(a == CGRect(x: 100, y: 200, width: 300, height: 60))
        #expect(a == b)
    }

    @Test func draggingPastTheDisplayEdgeStopsAtTheEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = SelectionGeometry.rect(from: CGPoint(x: 1800, y: 1000), to: CGPoint(x: 2500, y: 1300), within: bounds)
        #expect(rect == CGRect(x: 1800, y: 1000, width: 120, height: 80))
        let negative = SelectionGeometry.rect(from: CGPoint(x: 50, y: 40), to: CGPoint(x: -30, y: -20), within: bounds)
        #expect(negative == CGRect(x: 0, y: 0, width: 50, height: 40))
    }

    @Test func pixelRectOnATwoTimesDisplay() {
        let pixels = SelectionGeometry.pixelRect(CGRect(x: 10.25, y: 5.5, width: 100.5, height: 50.25), scale: 2)
        // 10.25×2=20.5→21，(10.25+100.5)×2=221.5→222；5.5×2=11，(5.5+50.25)×2=111.5→112。
        #expect(pixels == CGRect(x: 21, y: 11, width: 201, height: 101))
        #expect(SelectionGeometry.pixelRect(CGRect(x: 3, y: 4, width: 5, height: 6), scale: 1)
                == CGRect(x: 3, y: 4, width: 5, height: 6))
    }

    // MARK: 窗口命中

    @Test func clickPicksTheFrontmostWindowUnderTheMouse() {
        let front = CapturableWindow(id: 10, frame: CGRect(x: 100, y: 100, width: 300, height: 200))
        let back = CapturableWindow(id: 11, frame: CGRect(x: 50, y: 50, width: 800, height: 600))
        let windows = [front, back] // 从前到后
        #expect(SelectionGeometry.window(at: CGPoint(x: 150, y: 150), in: windows)?.id == 10)
        #expect(SelectionGeometry.window(at: CGPoint(x: 600, y: 500), in: windows)?.id == 11)
        #expect(SelectionGeometry.window(at: CGPoint(x: 10, y: 10), in: windows) == nil)
    }

    @Test func windowHighlightIsClippedToTheDisplay() {
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let window = CapturableWindow(id: 1, frame: CGRect(x: 1800, y: -20, width: 400, height: 300))
        #expect(SelectionGeometry.highlight(for: window, within: bounds) == CGRect(x: 1800, y: 0, width: 120, height: 280))
    }

    // MARK: 调整选区

    @Test func handlesAreFoundNearTheEdgesAndCorners() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 100)
        #expect(SelectionGeometry.hit(CGPoint(x: 102, y: 98), on: rect, tolerance: 6) == .handle(.topLeft))
        #expect(SelectionGeometry.hit(CGPoint(x: 200, y: 203), on: rect, tolerance: 6) == .handle(.bottom))
        #expect(SelectionGeometry.hit(CGPoint(x: 297, y: 150), on: rect, tolerance: 6) == .handle(.right))
        #expect(SelectionGeometry.hit(CGPoint(x: 200, y: 150), on: rect, tolerance: 6) == .inside)
        #expect(SelectionGeometry.hit(CGPoint(x: 400, y: 150), on: rect, tolerance: 6) == nil)
    }

    @Test func draggingAHandleMovesOnlyThatSide() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let rect = CGRect(x: 100, y: 100, width: 200, height: 100)
        #expect(SelectionGeometry.resize(rect, handle: .right, to: CGPoint(x: 350, y: 999), within: bounds)
                == CGRect(x: 100, y: 100, width: 250, height: 100))
        #expect(SelectionGeometry.resize(rect, handle: .topLeft, to: CGPoint(x: 80, y: 60), within: bounds)
                == CGRect(x: 80, y: 60, width: 220, height: 140))
    }

    @Test func draggingAHandlePastTheOppositeSideFlipsTheRect() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let rect = CGRect(x: 100, y: 100, width: 200, height: 100)
        #expect(SelectionGeometry.resize(rect, handle: .left, to: CGPoint(x: 400, y: 0), within: bounds)
                == CGRect(x: 300, y: 100, width: 100, height: 100))
    }

    @Test func movingStaysInsideTheDisplay() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let rect = CGRect(x: 100, y: 100, width: 200, height: 100)
        #expect(SelectionGeometry.move(rect, by: CGVector(dx: 50, dy: -20), within: bounds)
                == CGRect(x: 150, y: 80, width: 200, height: 100))
        #expect(SelectionGeometry.move(rect, by: CGVector(dx: 2000, dy: -500), within: bounds)
                == CGRect(x: 800, y: 0, width: 200, height: 100))
    }

    // MARK: 预设尺寸

    @Test func presetBoxIsCenteredOnTheMouseInPointsOfTheDisplay() {
        let bounds = CGRect(x: 0, y: 0, width: 2560, height: 1080)
        // 1280×720 像素在两倍屏上是 640×360 点。
        let box = SelectionGeometry.presetBox(pixelSize: CGSize(width: 1280, height: 720), scale: 2,
                                              centeredAt: CGPoint(x: 1000, y: 500), within: bounds)
        #expect(box == CGRect(x: 680, y: 320, width: 640, height: 360))
    }

    @Test func presetBoxNearTheEdgeIsPushedInside() {
        let bounds = CGRect(x: 0, y: 0, width: 2560, height: 1080)
        let box = SelectionGeometry.presetBox(pixelSize: CGSize(width: 1280, height: 720), scale: 2,
                                              centeredAt: CGPoint(x: 2500, y: 20), within: bounds)
        #expect(box == CGRect(x: 1920, y: 0, width: 640, height: 360))
    }

    @Test func presetBoxLargerThanTheDisplayIsCutToTheDisplay() {
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let box = SelectionGeometry.presetBox(pixelSize: CGSize(width: 3000, height: 1000), scale: 1,
                                              centeredAt: CGPoint(x: 960, y: 540), within: bounds)
        #expect(box == CGRect(x: 0, y: 40, width: 1920, height: 1000))
    }

    // MARK: 上次区域

    @Test func lastRegionComesBackOnTheSameDisplay() {
        let last = LastRegion(displayID: 2, rect: CGRect(x: 10, y: 20, width: 300, height: 200))
        let resolved = last.resolve(in: layout)
        #expect(resolved?.display.id == 2)
        #expect(resolved?.rect == CGRect(x: 10, y: 20, width: 300, height: 200))
    }

    @Test func lastRegionOnAMissingDisplayFallsBack() {
        let last = LastRegion(displayID: 99, rect: CGRect(x: 10, y: 20, width: 300, height: 200))
        #expect(last.resolve(in: layout) == nil)
    }

    @Test func lastRegionIsCutWhenTheDisplayGotSmaller() {
        let small = Display(id: 2, frame: CGRect(x: -1280, y: 0, width: 1280, height: 720), scale: 2)
        let last = LastRegion(displayID: 2, rect: CGRect(x: 1000, y: 500, width: 600, height: 400))
        #expect(last.resolve(in: ScreenLayout(displays: [main, small]))?.rect == CGRect(x: 1000, y: 500, width: 280, height: 220))
    }
}
