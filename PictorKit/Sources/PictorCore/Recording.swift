import CoreGraphics
import Foundation

// MARK: - 录制范围

/// 录屏的范围：屏内坐标（点，左上原点）和输出的像素宽高。宽高都是偶数，视频编码器要求。
public struct RecordingFrame: Equatable, Sendable {
    public var sourceRect: CGRect
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(sourceRect: CGRect, pixelWidth: Int, pixelHeight: Int) {
        self.sourceRect = sourceRect
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public enum VideoCodec: Equatable, Sendable {
    case h264, hevc
}

public enum RecordingGeometry {
    /// 把选区贴齐到像素、夹在屏内，宽高各去掉多出来的 1 像素凑成偶数。太小（不到 2 像素）返回 nil。
    public static func frame(for rect: CGRect, displaySize: CGSize, scale: CGFloat) -> RecordingFrame? {
        let pixels = SelectionGeometry.pixelRect(rect, scale: scale)
        let bounds = CGRect(x: 0, y: 0, width: (displaySize.width * scale).rounded(), height: (displaySize.height * scale).rounded())
        let clamped = pixels.intersection(bounds)
        guard !clamped.isNull else { return nil }
        let width = Int(clamped.width) / 2 * 2
        let height = Int(clamped.height) / 2 * 2
        guard width >= 2, height >= 2 else { return nil }
        let source = CGRect(x: clamped.minX / scale, y: clamped.minY / scale,
                            width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        return RecordingFrame(sourceRect: source, pixelWidth: width, pixelHeight: height)
    }

    /// H.264 最多 36864 个 16×16 宏块、边长不超过 4096 像素（4096×2304）；更大的用 HEVC。
    public static func codec(pixelWidth: Int, pixelHeight: Int) -> VideoCodec {
        let blocks = ((pixelWidth + 15) / 16) * ((pixelHeight + 15) / 16)
        return max(pixelWidth, pixelHeight) <= 4096 && blocks <= 36864 ? .h264 : .hevc
    }
}

// MARK: - 暂停

/// 录屏的暂停：暂停期间的帧丢掉，之后的帧时间往前挪，视频里看不出停过。时间用秒。
public struct PauseTimeline: Equatable, Sendable {
    private var pauses: [ClosedRange<Double>] = []
    private var pausedAt: Double?

    public init() {}

    public var isPaused: Bool { pausedAt != nil }

    public mutating func pause(at time: Double) {
        guard pausedAt == nil else { return }
        pausedAt = time
    }

    public mutating func resume(at time: Double) {
        guard let start = pausedAt else { return }
        pauses.append(start...max(start, time))
        pausedAt = nil
    }

    /// 时间为 t 的帧在视频里的时间；落在暂停里（包括暂停中、晚到的帧）返回 nil。
    public func adjusted(_ t: Double) -> Double? {
        if let pausedAt, t >= pausedAt { return nil }
        var shift = 0.0
        for pause in pauses {
            if pause.contains(t) { return nil }
            if pause.upperBound < t { shift += pause.upperBound - pause.lowerBound }
        }
        return t - shift
    }

    /// 在 time 停止时，视频在哪里结束：暂停中停止就停在按暂停的那一刻。
    public func end(at time: Double) -> Double {
        let stop = pausedAt.map { min($0, time) } ?? time
        let shift = pauses.filter { $0.upperBound <= stop }.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        return stop - shift
    }

    /// 从 start 到 now 实际录了多久，不算暂停。
    public func recordedDuration(start: Double, now: Double) -> Double {
        var paused = pauses.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        if let pausedAt { paused += max(0, now - pausedAt) }
        return max(0, now - start - paused)
    }
}

// MARK: - GIF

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

/// 剪 GIF 的头尾：留下开始时间落在 [start, end) 里的帧，至少留一帧。delays 单位是秒。
public enum GifTrim {
    public static func frames(delays: [Double], start: Double, end: Double) -> Range<Int> {
        guard !delays.isEmpty else { return 0..<0 }
        var starts: [Double] = []
        var t = 0.0
        for delay in delays {
            starts.append(t)
            t += delay
        }
        let epsilon = 1e-9
        let kept = starts.indices.filter { starts[$0] >= start - epsilon && starts[$0] < end - epsilon }
        if let first = kept.first, let last = kept.last { return first..<(last + 1) }
        // 范围里没有帧开始：留下包含 start 的那一帧。
        let index = starts.lastIndex(where: { $0 <= start + epsilon }) ?? 0
        return index..<(index + 1)
    }
}

// MARK: - 显示按键

/// 录屏时底部显示的按键：带 ⌘ ⌃ ⌥ 的组合键单独显示，连着打的普通键（含 ⇧）攒成一串，停顿超过 1 秒重新开始。
public struct KeystrokeDisplay: Equatable, Sendable {
    public static let maxLength = 20
    public static let typingGap = 1.0

    public private(set) var text = ""
    private var lastPlainAt: Double?

    public init() {}

    public mutating func press(_ combo: KeyCombo, at time: Double) {
        let isShortcut = !combo.modifiers.isDisjoint(with: [.command, .control, .option])
        if isShortcut {
            text = KeyComboFormatter.string(for: combo)
            lastPlainAt = nil
            return
        }
        let key = combo.keyCode == VirtualKey.space ? "␣" : KeyComboFormatter.string(for: KeyCombo(keyCode: combo.keyCode, modifiers: []))
        if let last = lastPlainAt, time - last <= Self.typingGap {
            text += key
        } else {
            text = key
        }
        if text.count > Self.maxLength { text = String(text.suffix(Self.maxLength)) }
        lastPlainAt = time
    }
}

// MARK: - 其他

/// 录了多久，写成「0:05」「12:34」「1:02:03」。
public enum DurationText {
    public static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// 保存文件夹下放录屏、录音的子文件夹。名字跟第一次创建时的界面语言，之后记住不变。
public enum RecordingFolder: String, Sendable {
    case recordings, audio

    public func defaultName(chinese: Bool) -> String {
        switch self {
        case .recordings: return chinese ? "录屏" : "Recordings"
        case .audio: return chinese ? "录音" : "Audio"
        }
    }
}

// MARK: - 点击高亮

/// 录屏的点击高亮圈：直接画进视频帧里（不靠屏幕上的窗口），所以只要录进视频就一定有。
public enum ClickRing {
    public static let duration = 0.6
    public static let baseRadius: CGFloat = 22

    /// 点击后 elapsed 秒时圆圈多大（像素）、多不透明；还没开始或已经淡完返回 nil。
    public static func appearance(elapsed: Double, scale: CGFloat) -> (radius: CGFloat, alpha: CGFloat)? {
        guard elapsed >= 0, elapsed < duration else { return nil }
        let progress = CGFloat(elapsed / duration)
        return (baseRadius * scale * (0.5 + 0.9 * progress), 1 - progress)
    }

    /// 鼠标点击（AppKit 全局坐标）在录制区域里的位置（像素，左上原点）；不在区域里返回 nil。
    /// display 是这块屏的 AppKit 全局范围，area 是区域在屏内的左上坐标（点）。
    public static func pixelPoint(appKit point: CGPoint, display: CGRect, area: CGRect, scale: CGFloat) -> CGPoint? {
        let local = CGPoint(x: point.x - display.minX, y: display.maxY - point.y)
        guard area.contains(local) else { return nil }
        return CGPoint(x: (local.x - area.minX) * scale, y: (local.y - area.minY) * scale)
    }
}
