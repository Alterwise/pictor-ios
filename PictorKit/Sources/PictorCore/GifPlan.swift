import Foundation

/// 把视频转成 GIF 的计划：在哪些时间点取帧、每帧停多久（百分之一秒）、缩到多大。
public struct GifPlan: Equatable, Sendable {
    public var frameTimes: [Double]
    /// 每帧的停留时间，单位百分之一秒（GIF 的最小单位）。按累计时间取整，总长和视频一致，不会越放越慢。
    public var delays: [Int]
    public var width: Int
    public var height: Int

    public static func make(duration: Double, fps: Int, sourceWidth: Int, sourceHeight: Int, maxSide: Int = 1280) -> GifPlan {
        let rate = Double(max(1, fps))
        let count = max(1, Int((max(0, duration) * rate - 1e-9).rounded(.up)))
        let times = (0..<count).map { Double($0) / rate }
        let delays = (0..<count).map { i in
            Int((Double(i + 1) * 100 / rate).rounded()) - Int((Double(i) * 100 / rate).rounded())
        }
        let longest = max(sourceWidth, sourceHeight)
        let factor = longest > maxSide ? Double(maxSide) / Double(longest) : 1
        let width = max(1, Int((Double(sourceWidth) * factor).rounded()))
        let height = max(1, Int((Double(sourceHeight) * factor).rounded()))
        return GifPlan(frameTimes: times, delays: delays, width: width, height: height)
    }
}

/// 录了多久，写成「0:05」「12:34」「1:02:03」。
public enum DurationText {
    public static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
