import CoreGraphics
import PictorCore
import Testing

struct RecordingGeometryTests {
    @Test func retinaAreaSnapsToEvenPixels() {
        // 左边 10.2 点贴齐到 20 像素，右边 110.5 点是 221 像素，宽 201 像素，去掉 1 像素凑偶数；高也一样。
        let frame = RecordingGeometry.frame(for: CGRect(x: 10.2, y: 20, width: 100.3, height: 50.5),
                                            displaySize: CGSize(width: 1512, height: 982), scale: 2)
        #expect(frame == RecordingFrame(sourceRect: CGRect(x: 10, y: 20, width: 100, height: 50),
                                        pixelWidth: 200, pixelHeight: 100))
    }

    @Test func oddPixelSizesLoseOnePixel() {
        let frame = RecordingGeometry.frame(for: CGRect(x: 0, y: 0, width: 333, height: 201),
                                            displaySize: CGSize(width: 2560, height: 1080), scale: 1)
        #expect(frame == RecordingFrame(sourceRect: CGRect(x: 0, y: 0, width: 332, height: 200),
                                        pixelWidth: 332, pixelHeight: 200))
    }

    @Test func areaIsClampedToTheDisplay() {
        let frame = RecordingGeometry.frame(for: CGRect(x: 2400, y: -30, width: 400, height: 200),
                                            displaySize: CGSize(width: 2560, height: 1080), scale: 1)
        #expect(frame == RecordingFrame(sourceRect: CGRect(x: 2400, y: 0, width: 160, height: 170),
                                        pixelWidth: 160, pixelHeight: 170))
    }

    @Test func tinyAreasAreRejected() {
        #expect(RecordingGeometry.frame(for: CGRect(x: 5, y: 5, width: 1, height: 40),
                                        displaySize: CGSize(width: 800, height: 600), scale: 1) == nil)
        #expect(RecordingGeometry.frame(for: CGRect(x: 900, y: 5, width: 40, height: 40),
                                        displaySize: CGSize(width: 800, height: 600), scale: 1) == nil)
    }

    @Test func bigFramesUseHEVC() {
        #expect(RecordingGeometry.codec(pixelWidth: 2560, pixelHeight: 1080) == .h264)
        #expect(RecordingGeometry.codec(pixelWidth: 4096, pixelHeight: 2304) == .h264)
        #expect(RecordingGeometry.codec(pixelWidth: 5120, pixelHeight: 2880) == .hevc)
        #expect(RecordingGeometry.codec(pixelWidth: 4096, pixelHeight: 2400) == .hevc)
    }
}

struct PauseTimelineTests {
    @Test func framesBeforeAnyPauseKeepTheirTime() {
        let timeline = PauseTimeline()
        #expect(timeline.adjusted(3.5) == 3.5)
        #expect(!timeline.isPaused)
    }

    @Test func pausedStretchIsDroppedAndLaterFramesMoveUp() {
        var timeline = PauseTimeline()
        timeline.pause(at: 10)
        #expect(timeline.isPaused)
        #expect(timeline.adjusted(9.9) == 9.9)
        #expect(timeline.adjusted(10.5) == nil)
        timeline.resume(at: 14)
        #expect(!timeline.isPaused)
        // 暂停时进来、晚到的帧也丢掉。
        #expect(timeline.adjusted(12) == nil)
        #expect(timeline.adjusted(15) == 11)
        timeline.pause(at: 20)
        timeline.resume(at: 21.5)
        #expect(timeline.adjusted(16) == 12)
        #expect(timeline.adjusted(30) == 24.5)
    }

    @Test func recordedDurationLeavesOutPauses() {
        var timeline = PauseTimeline()
        timeline.pause(at: 10)
        #expect(timeline.recordedDuration(start: 2, now: 13) == 8)
        timeline.resume(at: 14)
        #expect(timeline.recordedDuration(start: 2, now: 20) == 14)
    }

    @Test func videoEndsWhereRecordingStopped() {
        var timeline = PauseTimeline()
        #expect(timeline.end(at: 8) == 8)
        timeline.pause(at: 10)
        timeline.resume(at: 14)
        #expect(timeline.end(at: 20) == 16)
        // 暂停中停止：视频停在按暂停的那一刻。
        timeline.pause(at: 22)
        #expect(timeline.end(at: 30) == 18)
    }

    @Test func doublePauseAndResumeAreIgnored() {
        var timeline = PauseTimeline()
        timeline.pause(at: 5)
        timeline.pause(at: 7)
        timeline.resume(at: 8)
        timeline.resume(at: 9)
        #expect(timeline.adjusted(10) == 7)
    }
}

struct GifPlanTests {
    @Test func oneSecondAtFifteenFramesPerSecond() {
        let plan = GifPlan.make(duration: 1, fps: 15, sourceWidth: 800, sourceHeight: 600)
        #expect(plan.frameTimes.count == 15)
        #expect(plan.frameTimes.first == 0)
        #expect(abs(plan.frameTimes[3] - 0.2) < 0.0001)
        #expect(plan.delays == [7, 6, 7, 7, 6, 7, 7, 6, 7, 7, 6, 7, 7, 6, 7])
        #expect(plan.delays.reduce(0, +) == 100)
        #expect(plan.width == 800 && plan.height == 600)
    }

    @Test func longSideIsScaledTo1280() {
        let wide = GifPlan.make(duration: 0.5, fps: 15, sourceWidth: 2560, sourceHeight: 1080)
        #expect(wide.width == 1280 && wide.height == 540)
        let tall = GifPlan.make(duration: 0.5, fps: 15, sourceWidth: 2000, sourceHeight: 3000)
        #expect(tall.width == 853 && tall.height == 1280)
    }

    @Test func partialLastFrameStillCounts() {
        let plan = GifPlan.make(duration: 2.05, fps: 15, sourceWidth: 100, sourceHeight: 100)
        #expect(plan.frameTimes.count == 31)
        #expect(abs((plan.frameTimes.last ?? 0) - 2.0) < 0.0001)
    }

    @Test func emptyRecordingStillMakesOneFrame() {
        let plan = GifPlan.make(duration: 0, fps: 15, sourceWidth: 100, sourceHeight: 100)
        #expect(plan.frameTimes == [0])
        #expect(plan.delays == [7])
    }
}

struct GifTrimTests {
    @Test func keepsFramesStartingInsideTheRange() {
        // 每帧 0.1 秒：起点 0, 0.1, …, 0.9。
        let delays = Array(repeating: 0.1, count: 10)
        #expect(GifTrim.frames(delays: delays, start: 0.25, end: 0.65) == 3..<7)
        #expect(GifTrim.frames(delays: delays, start: 0, end: 1) == 0..<10)
    }

    @Test func alwaysKeepsAtLeastOneFrame() {
        let delays = Array(repeating: 0.1, count: 10)
        #expect(GifTrim.frames(delays: delays, start: 0.42, end: 0.43) == 4..<5)
        #expect(GifTrim.frames(delays: delays, start: 5, end: 6) == 9..<10)
    }
}

struct KeystrokeDisplayTests {
    @Test func shortcutsReplaceWhatWasShown() {
        var display = KeystrokeDisplay()
        display.press(KeyCombo(keyCode: VirtualKey.four, modifiers: [.command, .shift]), at: 0)
        #expect(display.text == "⇧⌘4")
        display.press(KeyCombo(keyCode: VirtualKey.c, modifiers: [.command]), at: 0.3)
        #expect(display.text == "⌘C")
    }

    @Test func plainTypingAddsUpUntilAPause() {
        var display = KeystrokeDisplay()
        display.press(KeyCombo(keyCode: VirtualKey.h, modifiers: []), at: 0)
        display.press(KeyCombo(keyCode: VirtualKey.i, modifiers: [.shift]), at: 0.4)
        display.press(KeyCombo(keyCode: VirtualKey.returnKey, modifiers: []), at: 0.8)
        #expect(display.text == "HI↩")
        display.press(KeyCombo(keyCode: VirtualKey.a, modifiers: []), at: 3)
        #expect(display.text == "A")
    }

    @Test func plainKeyAfterAShortcutStartsOver() {
        var display = KeystrokeDisplay()
        display.press(KeyCombo(keyCode: VirtualKey.s, modifiers: [.command]), at: 0)
        display.press(KeyCombo(keyCode: VirtualKey.x, modifiers: []), at: 0.2)
        #expect(display.text == "X")
    }

    @Test func longTypingKeepsTheTail() {
        var display = KeystrokeDisplay()
        let keys = [VirtualKey.a, VirtualKey.b, VirtualKey.c, VirtualKey.d, VirtualKey.e, VirtualKey.f]
        for round in 0..<4 {
            for (i, key) in keys.enumerated() {
                display.press(KeyCombo(keyCode: key, modifiers: []), at: Double(round * 6 + i) * 0.1)
            }
        }
        #expect(display.text == "EFABCDEFABCDEFABCDEF")
        #expect(display.text.count == KeystrokeDisplay.maxLength)
    }
}

struct DurationTextTests {
    @Test func clockStyle() {
        #expect(DurationText.clock(0) == "0:00")
        #expect(DurationText.clock(5.9) == "0:05")
        #expect(DurationText.clock(754) == "12:34")
        #expect(DurationText.clock(3723) == "1:02:03")
        #expect(DurationText.clock(-3) == "0:00")
    }
}

struct RecordingFolderTests {
    @Test func namesFollowTheLanguageAtCreation() {
        #expect(RecordingFolder.recordings.defaultName(chinese: true) == "录屏")
        #expect(RecordingFolder.recordings.defaultName(chinese: false) == "Recordings")
        #expect(RecordingFolder.audio.defaultName(chinese: true) == "录音")
        #expect(RecordingFolder.audio.defaultName(chinese: false) == "Audio")
    }
}

struct ClickRingTests {
    @Test func ringGrowsAndFadesOverSixTenthsOfASecond() {
        // 半径从 0.5 倍长到 1.4 倍（基准 22 点），透明度从 1 降到 0；2 倍屏按像素算。
        let start = ClickRing.appearance(elapsed: 0, scale: 2)
        #expect(start?.radius == 22)
        #expect(start?.alpha == 1)
        let middle = ClickRing.appearance(elapsed: 0.3, scale: 2)
        #expect(middle.map { abs($0.radius - 41.8) < 0.001 } == true)
        #expect(middle.map { abs($0.alpha - 0.5) < 0.001 } == true)
        #expect(ClickRing.appearance(elapsed: 0.6, scale: 2) == nil)
        #expect(ClickRing.appearance(elapsed: -0.1, scale: 2) == nil)
    }

    @Test func clickPositionInsideTheRecordedArea() {
        // 区域在屏内 (100, 50) 起、宽 400 高 300 点，2 倍屏；屏在全局 (0, 0)、高 956 点。
        // 鼠标在 AppKit 全局 (150, 856)：屏内左上坐标 (150, 100)，区域里 (50, 50) 点 = (100, 100) 像素。
        let display = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let area = CGRect(x: 100, y: 50, width: 400, height: 300)
        #expect(ClickRing.pixelPoint(appKit: CGPoint(x: 150, y: 856), display: display, area: area, scale: 2) == CGPoint(x: 100, y: 100))
        // 区域外的点击不画。
        #expect(ClickRing.pixelPoint(appKit: CGPoint(x: 900, y: 856), display: display, area: area, scale: 2) == nil)
    }
}
