import PictorCore
import Testing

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

struct DurationTextTests {
    @Test func clockStyle() {
        #expect(DurationText.clock(0) == "0:00")
        #expect(DurationText.clock(5.9) == "0:05")
        #expect(DurationText.clock(754) == "12:34")
        #expect(DurationText.clock(3723) == "1:02:03")
        #expect(DurationText.clock(-3) == "0:00")
    }
}
