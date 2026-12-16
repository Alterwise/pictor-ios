import CoreGraphics

/// 长截图面板里预览的排版：整张长图按预览区缩小显示，图越长缩得越小；
/// 缩到 minWidth 还放不下时宽度不再缩，预览区里面上下滚。小图不放大（每像素最多 maxScale 点）。
public struct ScrollPreviewLayout: Equatable, Sendable {
    public var viewport: CGSize
    public var minWidth: CGFloat
    public var maxScale: CGFloat

    public init(viewport: CGSize, minWidth: CGFloat, maxScale: CGFloat) {
        self.viewport = viewport
        self.minWidth = minWidth
        self.maxScale = maxScale
    }

    /// 长图每像素在预览里显示成几点。
    public func scale(forImage size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0, viewport.width > 0, viewport.height > 0 else { return 0 }
        let fit = min(viewport.width / size.width, viewport.height / size.height)
        let narrowest = min(minWidth, viewport.width) / size.width
        return min(maxScale, max(fit, narrowest))
    }

    /// 长图在预览里显示多大（点）。
    public func displaySize(forImage size: CGSize) -> CGSize {
        let scale = scale(forImage: size)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// 预览区最多能往下滚多少点（图整张放得下时是 0）。
    public func maxOffset(forImage size: CGSize) -> CGFloat {
        max(0, displaySize(forImage: size).height - viewport.height)
    }
}

/// 预览要不要跟着最新接上的内容往下滚：默认跟；用户在预览里往上翻时不跟，
/// 再接上新内容、或者用户自己翻回最底下，又跟。
public struct ScrollPreviewFollow: Equatable, Sendable {
    public private(set) var isFollowing = true
    /// 离最底下不到这么多点算回到了底部。
    public static let bottomSlack: CGFloat = 6

    public init() {}

    /// 用户自己滚了预览（offset 是现在滚到的位置）。
    public mutating func userScrolled(offset: CGFloat, maxOffset: CGFloat) {
        isFollowing = offset >= maxOffset - Self.bottomSlack
    }

    /// 接上了新内容。
    public mutating func contentAppended() {
        isFollowing = true
    }

    /// 预览这次该滚到哪：跟随时滚到最底下（最新接上的那段和下面的底栏）；不跟随时停在用户翻到的地方。
    public func offset(current: CGFloat, maxOffset: CGFloat) -> CGFloat {
        isFollowing ? maxOffset : min(max(0, current), maxOffset)
    }
}

/// 长截图用到的画面：第一屏、每次新接上的那几行、最新一帧（底栏从它取），按拼接方案接成长图。
public struct ScrollPieces {
    public let width: Int
    private var first: CGImage?
    private var firstIndex = 0
    private var strips: [Int: CGImage] = [:]
    private var latest: CGImage?

    public init(width: Int) {
        self.width = width
    }

    /// 拼接器处理完一帧后调用：result 是 add 的结果，previousReference 是 add 之前的 referenceIndex，
    /// crop 从这一帧里取出几行（拷贝成独立的图）。返回预览要不要刷新。
    public mutating func record(_ result: ScrollStitcher.Result, stitcher: ScrollStitcher, previousReference: Int,
                                rowCount: Int, crop: (Range<Int>) -> CGImage?) -> Bool {
        switch result {
        case .first:
            firstIndex = stitcher.referenceIndex
            first = crop(0..<rowCount)
            latest = first
            return true
        case let .appended(added):
            // 新接上的是底栏上面那几行。
            let bottom = stitcher.frameHeight - stitcher.footer
            strips[stitcher.referenceIndex] = crop((bottom - added)..<bottom)
            latest = crop(0..<rowCount)
            return true
        case .unchanged:
            // 拼接器把基准换成了这一帧（画面没变，但第一帧里一闪而过的东西没了）：底栏和还没接过内容时的第一屏都从这一帧取。
            guard stitcher.referenceIndex != previousReference else { return false }
            let image = crop(0..<rowCount)
            latest = image
            guard stitcher.plan.segments.count == 1 else { return false }
            first = image
            firstIndex = stitcher.referenceIndex
            return true
        case .mismatch, .reachedLimit:
            return false
        }
    }

    /// 按拼接方案把各段接起来。maxWidth 不为空时缩小（预览用）。
    public func compose(_ stitcher: ScrollStitcher, maxWidth: CGFloat? = nil) -> CGImage? {
        let plan = stitcher.plan
        guard plan.height > 0, width > 0, let first else { return nil }
        let factor = maxWidth.map { min(1, $0 / CGFloat(width)) } ?? 1
        let outWidth = max(1, Int((CGFloat(width) * factor).rounded()))
        let outHeight = max(1, Int((CGFloat(plan.height) * factor).rounded()))
        guard let ctx = CGContext(data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.interpolationQuality = factor < 1 ? .medium : .none
        var y = 0
        for segment in plan.segments {
            let source: CGImage?
            var rows = segment.rows
            if segment.frame == firstIndex {
                source = first
            } else if segment.frame == stitcher.referenceIndex, rows.upperBound == stitcher.frameHeight, stitcher.footer > 0,
                      segment.rows.count == stitcher.footer {
                source = latest
            } else {
                source = strips[segment.frame]
                rows = 0..<segment.rows.count
            }
            guard let source, let piece = source.cropping(to: CGRect(x: 0, y: rows.lowerBound, width: width, height: rows.count))
            else { y += segment.rows.count; continue }
            // CGContext 原点在左下：从上往下排。
            let top = CGFloat(y) * factor, h = CGFloat(segment.rows.count) * factor
            ctx.draw(piece, in: CGRect(x: 0, y: CGFloat(outHeight) - top - h, width: CGFloat(outWidth), height: h))
            y += segment.rows.count
        }
        return ctx.makeImage()
    }
}

/// 限制刷新频率：最多每 interval 秒一次；间隔没到就约到点再刷（只约一次），最后一次变化不会漏掉。
public struct RefreshThrottle: Sendable {
    public enum Decision: Equatable, Sendable {
        /// 现在就刷。
        case now
        /// 过这么多秒再刷（到点调 fire）。
        case after(Double)
        /// 已经约好了，不用再约。
        case pending
    }

    public let interval: Double
    public private(set) var isPending = false
    private var last = -Double.infinity

    public init(interval: Double) {
        self.interval = interval
    }

    /// 有变化要刷新（time 是现在的时间，秒）。
    public mutating func request(at time: Double) -> Decision {
        if isPending { return .pending }
        let wait = last + interval - time
        guard wait > 0 else {
            last = time
            return .now
        }
        isPending = true
        return .after(wait)
    }

    /// 约好的时间到了，现在刷。
    public mutating func fire(at time: Double) {
        isPending = false
        last = time
    }

    public mutating func reset() {
        isPending = false
        last = -.infinity
    }
}

/// 长截图取帧的闸门。长截图开始时排除的是当时已有的 Pictor 窗口，之后再开区域截图，遮罩（压暗全屏）会被录进来。
/// 遮罩开着时暂停；按帧的拍摄时间判断：暂停期间拍的、恢复后 grace 秒内拍的（遮罩还在淡出）都不要，
/// 暂停之前拍好、之后才送到的照收。遮罩开着时用户滚不了下面的页面，跳过这些帧不会漏内容。
public struct FrameGate: Sendable {
    public let grace: Double
    private var pausedAt: Double?
    private var lastPause = -Double.infinity
    private var lastResume = -Double.infinity

    public init(grace: Double = 0.3) {
        self.grace = grace
    }

    public var isPaused: Bool { pausedAt != nil }

    public mutating func pause(at time: Double) {
        guard pausedAt == nil else { return }
        pausedAt = time
    }

    public mutating func resume(at time: Double) {
        guard let pausedAt else { return }
        lastPause = pausedAt
        lastResume = time
        self.pausedAt = nil
    }

    public mutating func reset() {
        self = FrameGate(grace: grace)
    }

    /// 这个时间拍的帧要不要。
    public func accepts(frameAt time: Double) -> Bool {
        if let pausedAt { return time < pausedAt }
        return time < lastPause || time >= lastResume + grace
    }
}
