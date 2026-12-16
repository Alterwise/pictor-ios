import CoreGraphics
import PictorCore
import Testing

struct ScrollPreviewLayoutTests {
    // 预览区 200×300 点，最窄 100 点；长图每像素最多显示成 0.5 点（2 倍屏上不放大）。
    let layout = ScrollPreviewLayout(viewport: CGSize(width: 200, height: 300), minWidth: 100, maxScale: 0.5)

    @Test func shortImageFillsTheWidth() {
        #expect(layout.displaySize(forImage: CGSize(width: 400, height: 500)) == CGSize(width: 200, height: 250))
        #expect(layout.maxOffset(forImage: CGSize(width: 400, height: 500)) == 0)
    }

    @Test func longerImagesShrinkToShowTheWholeImage() {
        let widths = [600.0, 900, 1200].map { layout.displaySize(forImage: CGSize(width: 400, height: $0)).width }
        #expect(widths[0] > widths[1] && widths[1] > widths[2])
        let size = layout.displaySize(forImage: CGSize(width: 400, height: 900))
        #expect(abs(size.height - 300) < 0.001)
        #expect(layout.maxOffset(forImage: CGSize(width: 400, height: 900)) == 0)
    }

    @Test func veryLongImageKeepsTheMinimumWidthAndScrolls() {
        let image = CGSize(width: 400, height: 4000)
        #expect(layout.displaySize(forImage: image) == CGSize(width: 100, height: 1000))
        #expect(layout.scale(forImage: image) == 0.25)
        #expect(layout.maxOffset(forImage: image) == 700)
    }

    @Test func smallImageIsNotEnlarged() {
        #expect(layout.displaySize(forImage: CGSize(width: 100, height: 80)) == CGSize(width: 50, height: 40))
    }

    @Test func emptyImageOrViewportShowsNothing() {
        #expect(layout.displaySize(forImage: .zero) == .zero)
        let none = ScrollPreviewLayout(viewport: .zero, minWidth: 100, maxScale: 0.5)
        #expect(none.displaySize(forImage: CGSize(width: 400, height: 900)) == .zero)
        #expect(none.maxOffset(forImage: CGSize(width: 400, height: 900)) == 0)
    }
}

struct ScrollPreviewFollowTests {
    @Test func followsTheBottomByDefault() {
        let follow = ScrollPreviewFollow()
        #expect(follow.isFollowing)
        #expect(follow.offset(current: 50, maxOffset: 700) == 700)
    }

    @Test func scrollingUpPausesAndKeepsThePlace() {
        var follow = ScrollPreviewFollow()
        follow.userScrolled(offset: 300, maxOffset: 700)
        #expect(!follow.isFollowing)
        #expect(follow.offset(current: 300, maxOffset: 700) == 300)
        #expect(follow.offset(current: 900, maxOffset: 700) == 700)
        #expect(follow.offset(current: -20, maxOffset: 700) == 0)
    }

    @Test func newContentResumesFollowing() {
        var follow = ScrollPreviewFollow()
        follow.userScrolled(offset: 300, maxOffset: 700)
        follow.contentAppended()
        #expect(follow.isFollowing)
        #expect(follow.offset(current: 300, maxOffset: 760) == 760)
    }

    @Test func backAtTheBottomResumesFollowing() {
        var follow = ScrollPreviewFollow()
        follow.userScrolled(offset: 690, maxOffset: 700)
        #expect(!follow.isFollowing)
        follow.userScrolled(offset: 697, maxOffset: 700)
        #expect(follow.isFollowing)
    }
}

struct LatestAddedTests {
    @Test func latestAddedRowsAreTheNewestStripAboveTheFooter() {
        let body: [UInt64] = (0..<300).map { UInt64(1000 + $0) }
        let footer: [UInt64] = (0..<10).map { UInt64(500 + $0) }
        func frame(_ offset: Int) -> [UInt64] { Array(body[offset..<(offset + 60)]) + footer }
        var stitcher = ScrollStitcher(frameHeight: 70)
        _ = stitcher.add(frame(0))
        #expect(stitcher.latestAdded == nil)
        _ = stitcher.add(frame(20))
        #expect(stitcher.latestAdded == 60..<80)
        _ = stitcher.add(frame(45))
        #expect(stitcher.latestAdded == 80..<105)
        _ = stitcher.add(frame(45))
        #expect(stitcher.latestAdded == 80..<105)
    }
}

/// 人工画的帧：内容第 i 行涂成编码了 i 的颜色，底栏每行一个固定颜色；拼出来再按颜色读回行号。
private enum FakeFrames {
    static let width = 4
    static let footerRows = 10

    static func image(rows: [(UInt8, UInt8, UInt8)]) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * rows.count * 4)
        for (y, color) in rows.enumerated() {
            for x in 0..<width {
                let i = (y * width + x) * 4
                bytes[i] = color.2
                bytes[i + 1] = color.1
                bytes[i + 2] = color.0
            }
        }
        let ctx = CGContext(data: &bytes, width: width, height: rows.count, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        return ctx.makeImage()!
    }

    static func frame(at offset: Int, visible: Int) -> CGImage {
        let content = (offset..<(offset + visible)).map { (UInt8($0 & 255), UInt8($0 >> 8), UInt8(7)) }
        let footer = (0..<footerRows).map { (UInt8($0), UInt8(0), UInt8(200)) }
        return image(rows: content + footer)
    }

    static func fingerprints(at offset: Int, visible: Int) -> [UInt64] {
        (offset..<(offset + visible)).map { UInt64(1000 + $0) } + (0..<footerRows).map { UInt64(500 + $0) }
    }

    /// 读回每行：内容行给行号，底栏给 -1-r。
    static func decode(_ image: CGImage) -> [Int] {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (0..<h).map { y in
            let i = y * w * 4
            let b = Int(bytes[i]), g = Int(bytes[i + 1]), r = Int(bytes[i + 2])
            return b == 200 ? -1 - r : r + g * 256
        }
    }
}

struct ScrollPiecesTests {
    @Test func composedImageHasEveryRowOnceAndTheFooterOnce() {
        var stitcher = ScrollStitcher(frameHeight: 70)
        var pieces = ScrollPieces(width: FakeFrames.width)
        for offset in [0, 0, 20, 45, 45] {
            let image = FakeFrames.frame(at: offset, visible: 60)
            let previous = stitcher.referenceIndex
            let result = stitcher.add(FakeFrames.fingerprints(at: offset, visible: 60))
            _ = pieces.record(result, stitcher: stitcher, previousReference: previous, rowCount: 70) {
                image.cropping(to: CGRect(x: 0, y: $0.lowerBound, width: FakeFrames.width, height: $0.count))
            }
        }
        let composed = pieces.compose(stitcher)
        #expect(composed?.width == FakeFrames.width)
        #expect(composed.map(FakeFrames.decode) == Array(0..<105) + (0..<10).map { -1 - $0 })
    }

    @Test func previewIsScaledDownToTheRequestedWidth() {
        var stitcher = ScrollStitcher(frameHeight: 70)
        var pieces = ScrollPieces(width: FakeFrames.width)
        for offset in [0, 20] {
            let image = FakeFrames.frame(at: offset, visible: 60)
            let previous = stitcher.referenceIndex
            let result = stitcher.add(FakeFrames.fingerprints(at: offset, visible: 60))
            _ = pieces.record(result, stitcher: stitcher, previousReference: previous, rowCount: 70) {
                image.cropping(to: CGRect(x: 0, y: $0.lowerBound, width: FakeFrames.width, height: $0.count))
            }
        }
        let preview = pieces.compose(stitcher, maxWidth: 2)
        #expect(preview?.width == 2)
        #expect(preview?.height == 45)
    }

    @Test func recordReportsWhenThePreviewChanges() {
        var stitcher = ScrollStitcher(frameHeight: 70)
        var pieces = ScrollPieces(width: FakeFrames.width)
        var changes: [Bool] = []
        for offset in [0, 20, 20] {
            let image = FakeFrames.frame(at: offset, visible: 60)
            let previous = stitcher.referenceIndex
            let result = stitcher.add(FakeFrames.fingerprints(at: offset, visible: 60))
            changes.append(pieces.record(result, stitcher: stitcher, previousReference: previous, rowCount: 70) {
                image.cropping(to: CGRect(x: 0, y: $0.lowerBound, width: FakeFrames.width, height: $0.count))
            })
        }
        // 第一帧、接上新内容要刷新预览；接过内容之后画面没变不用刷新。
        #expect(changes == [true, true, false])
    }
}

struct RefreshThrottleTests {
    @Test func refreshesAtMostOncePerIntervalAndNeverDropsTheLastChange() {
        var throttle = RefreshThrottle(interval: 0.3)
        #expect(throttle.request(at: 0) == .now)
        // 间隔没到：约到 0.3 秒再刷，期间再来的变化不重复约。
        #expect(throttle.request(at: 0.1) == .after(0.3 - 0.1))
        #expect(throttle.request(at: 0.2) == .pending)
        throttle.fire(at: 0.3)
        #expect(throttle.request(at: 0.4) == .after(0.3 + 0.3 - 0.4))
        throttle.fire(at: 0.6)
        #expect(throttle.request(at: 1.0) == .now)
    }

    @Test func resetForgetsThePreviousSession() {
        var throttle = RefreshThrottle(interval: 0.3)
        _ = throttle.request(at: 5)
        _ = throttle.request(at: 5.1)
        throttle.reset()
        #expect(!throttle.isPending)
        #expect(throttle.request(at: 5.15) == .now)
    }
}

/// 长截图进行中又开了区域截图：遮罩（压暗）会被录进来。遮罩开着时、刚关后遮罩还在淡出时拍的帧都不要。
struct FrameGateTests {
    @Test func framesTakenWhileTheOverlayIsUpAreDropped() {
        var gate = FrameGate(grace: 0.3)
        #expect(gate.accepts(frameAt: 1.0))
        gate.pause(at: 2.0)
        #expect(gate.isPaused)
        // 暂停前拍的、暂停后才送到的帧照收
        #expect(gate.accepts(frameAt: 1.9))
        #expect(!gate.accepts(frameAt: 2.1))
        gate.resume(at: 5.0)
        #expect(!gate.isPaused)
        // 暂停期间拍的、恢复后才送到的帧不要；恢复后 0.3 秒内（遮罩在淡出）也不要
        #expect(!gate.accepts(frameAt: 4.9))
        #expect(!gate.accepts(frameAt: 5.2))
        #expect(gate.accepts(frameAt: 5.31))
        #expect(gate.accepts(frameAt: 1.9))
    }

    @Test func aNewCaptureStartsOpen() {
        var gate = FrameGate(grace: 0.3)
        gate.pause(at: 2)
        gate.reset()
        #expect(!gate.isPaused)
        #expect(gate.accepts(frameAt: 2.5))
    }

    @Test func dimmedFramesOfADarkPageWouldOtherwiseLookUnchanged() {
        // 深色页面压暗 38% 后每行只暗十几级，在「整行一起变暗」的容许范围里，会被当成「没变」拿去当基准，
        // 长图里就会混进压暗的画面，所以必须在送进拼接器之前挡掉。
        let page: [[UInt8]] = (0..<200).map { i in
            (0..<32).map { k in
                var x = UInt64(i * 32 + k + 1) &* 0x9E37_79B9_7F4A_7C15
                x ^= x >> 31
                return UInt8(20 + x % 30)
            }
        }
        func frame(_ offset: Int, dim: Bool) -> [RowSignature] {
            page[offset..<(offset + 60)].map { RowSignature(dim ? $0.map { UInt8(Double($0) * 0.62) } : $0) }
        }
        var stitcher = ScrollStitcher(frameHeight: 60, tolerance: 6)
        var gate = FrameGate(grace: 0.3)
        var results: [ScrollStitcher.Result] = []
        let frames: [(time: Double, rows: [RowSignature])] = [
            (0.0, frame(0, dim: false)), (1.0, frame(0, dim: true)), (1.1, frame(0, dim: true)), (2.5, frame(15, dim: false)),
        ]
        gate.pause(at: 0.9)
        gate.resume(at: 2.0)
        var used: [Double] = []
        for (time, rows) in frames where gate.accepts(frameAt: time) {
            used.append(time)
            results.append(stitcher.add(rows))
        }
        #expect(used == [0.0, 2.5])
        #expect(results == [.first, .appended(rows: 15)])
        // 对照：不挡的话压暗的帧被当成「没变」
        var unguarded = ScrollStitcher(frameHeight: 60, tolerance: 6)
        _ = unguarded.add(frame(0, dim: false))
        #expect(unguarded.add(frame(0, dim: true)) == .unchanged)
    }
}
