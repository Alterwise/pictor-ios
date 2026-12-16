import Foundation

/// 长图里的一段：从第 frame 帧（按送进来的顺序编号，从 0 开始）取 rows 这几行。
public struct StitchSegment: Equatable, Sendable {
    public var frame: Int
    public var rows: Range<Int>

    public init(frame: Int, rows: Range<Int>) {
        self.frame = frame
        self.rows = rows
    }
}

/// 一行的特征：把这一行切成若干块，每块的平均亮度。屏幕截图里同一行在两帧之间常有 1～2 级的颜色抖动，
/// 所以不比像素是否完全相等，而是每块都差不超过容差就算同一行。整行一个颜色时是空的（纯色行，没内容，不参与比对）。
public struct RowSignature: Equatable, Sendable {
    public var values: [UInt8]

    public init(_ values: [UInt8]) {
        self.values = values
    }

    public static let blank = RowSignature([])
    public var isBlank: Bool { values.isEmpty }

    /// 用一个数当特征（精确比较、测试用）：0 当纯色行。
    public init(fingerprint: UInt64) {
        values = fingerprint == 0 ? [] : withUnsafeBytes(of: fingerprint.bigEndian) { Array($0) }
    }

    /// 整行一起变亮、变暗最多这么多级也算同一行（网页把鼠标下的消息垫上浅灰底、选中时整行变色，都是整行一起变）。
    public static let maxRowShift = 24

    /// 两行是不是基本一样：都是纯色行，或者至少九成的块（扣掉整行一起变的那部分）差不超过 tolerance
    /// （认底栏用：底栏两端的圆角会露出在动的桌面）。
    public func mostlySimilar(to other: RowSignature, tolerance: Int) -> Bool {
        if isBlank || other.isBlank { return isBlank == other.isBlank }
        guard values.count == other.values.count else { return false }
        let diffs = values.indices.map { Int(values[$0]) - Int(other.values[$0]) }.sorted()
        let shift = diffs[diffs.count / 2]
        guard abs(shift) <= Self.maxRowShift else { return false }
        let close = diffs.filter { abs($0 - shift) <= tolerance }.count
        return close * 10 >= values.count * 9
    }

    /// 两行是不是同一行：都是纯色行，或者扣掉整行一起变亮变暗的部分（最多 maxRowShift 级）后，每块都差不超过 tolerance。
    /// 也就是各块的差值起伏不超过 2 × tolerance。整行偏移为 0 时和「每块都差不超过 tolerance」一样。
    public func similar(to other: RowSignature, tolerance: Int) -> Bool {
        guard values.count == other.values.count else { return false }
        guard !values.isEmpty else { return true }
        var low = Int.max, high = Int.min
        for index in values.indices {
            let diff = Int(values[index]) - Int(other.values[index])
            if diff < low { low = diff }
            if diff > high { high = diff }
            if high - low > 2 * tolerance { return false }
        }
        return max(abs(low), abs(high)) <= tolerance + Self.maxRowShift
    }
}

/// 拼接方案：按顺序把各段接起来就是长图。
public struct StitchPlan: Equatable, Sendable {
    public var segments: [StitchSegment]
    public var height: Int { segments.reduce(0) { $0 + $1.rows.count } }
}

/// 滚动长截图的拼接：每帧给一串行特征（纯色的行为空），算出和上一张用上的帧差了几行，
/// 把滚出来的新内容接到下面。顶上、底下固定不动的栏（吸顶导航、底部输入框）只保留一次。
/// 对不上（滚太快、两帧没有重叠）时不拼，报 mismatch，等用户滚回能接上的地方。
public struct ScrollStitcher: Sendable {
    public enum Result: Equatable, Sendable {
        case first
        case appended(rows: Int)
        case unchanged
        case mismatch
        case reachedLimit
    }

    public let frameHeight: Int
    public let maxHeight: Int
    /// 两行每块亮度差多少以内算同一行。
    public let tolerance: Int
    /// 顶上、底下固定不动的行数（第一次滚动时定下来）。
    public private(set) var header = 0
    public private(set) var footer = 0
    /// 当前的基准帧编号：最近一张接上的帧，或之后判成「没变」的最新一帧（底栏从它取）。
    public private(set) var referenceIndex = -1

    private var body: [StitchSegment] = []
    private var reference: [RowSignature] = []
    private var nextIndex = 0
    private var calibrated = false

    public init(frameHeight: Int, maxHeight: Int = 30_000, tolerance: Int = 0) {
        self.frameHeight = frameHeight
        self.maxHeight = maxHeight
        self.tolerance = tolerance
    }

    public var plan: StitchPlan {
        var segments = body
        if footer > 0, referenceIndex >= 0 {
            segments.append(StitchSegment(frame: referenceIndex, rows: (frameHeight - footer)..<frameHeight))
        }
        return StitchPlan(segments: segments)
    }

    public var height: Int { plan.height }

    /// 最近一次新接上的那段在长图里的行（预览里提示用）；还没接过内容时为空。
    public var latestAdded: Range<Int>? {
        guard body.count > 1, let last = body.last else { return nil }
        let start = body.dropLast().reduce(0) { $0 + $1.rows.count }
        return start..<(start + last.rows.count)
    }

    /// 送进一帧，每行一个数当特征（0 是纯色行）。
    public mutating func add(_ rows: [UInt64]) -> Result {
        add(rows.map(RowSignature.init(fingerprint:)))
    }

    /// 送进一帧。返回这一帧有没有用上。
    public mutating func add(_ rows: [RowSignature]) -> Result {
        let index = nextIndex
        nextIndex += 1
        guard rows.count == frameHeight else { return .mismatch }
        guard referenceIndex >= 0 else {
            reference = rows
            referenceIndex = index
            body = [StitchSegment(frame: index, rows: 0..<frameHeight)]
            return .first
        }
        guard let match = Self.match(from: reference, to: rows, tolerance: tolerance) else { return .mismatch }
        guard case let .moved(shift, top, bottom) = match else {
            // 没变：基准换成最新这一帧。第一帧里一闪而过的东西（刚出现的框线、动画）就不会一直拖着后面对不上。
            reference = rows
            referenceIndex = index
            if body.count == 1 { body[0] = StitchSegment(frame: index, rows: body[0].rows) }
            return .unchanged
        }
        if height + shift > maxHeight { return .reachedLimit }
        if !calibrated {
            header = top
            footer = bottom
            calibrated = true
            body[0].rows = 0..<(frameHeight - footer)
        }
        body.append(StitchSegment(frame: index, rows: (frameHeight - footer - shift)..<(frameHeight - footer)))
        reference = rows
        referenceIndex = index
        return .appended(rows: shift)
    }

    enum Match: Equatable {
        case unchanged
        /// 往上滚了 shift 行；top 是第一行在动的内容的位置（上面是固定的顶栏），bottom 是底下固定不动的行数。
        case moved(shift: Int, top: Int, bottom: Int)
    }

    /// 两帧比较：底下从下往上数一模一样的行当底栏；其余部分只看「同一位置变了」的行，
    /// 找让这些行和旧帧往下错开 shift 行后对上最多的位移。顶栏里有几行在变（窗口标题栏变色、时钟）也不影响。
    /// 纯色行两边都是时不算数。变的行太少（光标闪烁）算没变；找不到位移时，变的不到 15% 也算没变，否则返回 nil（对不上）。
    static func match(from a: [RowSignature], to b: [RowSignature], tolerance: Int) -> Match? {
        let n = a.count
        func same(_ x: RowSignature, _ y: RowSignature) -> Bool { x.similar(to: y, tolerance: tolerance) }
        func mostlySame(_ x: RowSignature, _ y: RowSignature) -> Bool { x.mostlySimilar(to: y, tolerance: tolerance) }
        var strictBottom = 0
        while strictBottom < n, same(a[n - 1 - strictBottom], b[n - 1 - strictBottom]) { strictBottom += 1 }
        if strictBottom == n { return .unchanged }
        // 底栏两端露出在动的桌面时，底下几行不会完全一样：先按「基本一样」认一遍底栏，在它上面找位移。
        var looseBottom = strictBottom
        while looseBottom < n, mostlySame(a[n - 1 - looseBottom], b[n - 1 - looseBottom]) { looseBottom += 1 }
        let strictChanged = (0..<(n - strictBottom)).filter { !same(a[$0], b[$0]) }
        if strictChanged.count <= max(2, n / 50) || looseBottom == n { return .unchanged }

        /// 在 limit 以上找位移：只用同一位置变了的行，对上最多的位移；对上的要够多、够准（八成）。
        func findShift(limit: Int) -> (shift: Int, rows: [Int])? {
            let changedRows = (0..<limit).filter { !same(a[$0], b[$0]) }
            let minOverlap = max(4, limit / 10)
            guard limit > minOverlap else { return nil }
            var best: (shift: Int, matches: Int)?
            for shift in 1...(limit - minOverlap) {
                var informative = 0, matches = 0
                for i in changedRows {
                    guard i < limit - shift else { break }
                    let x = b[i], y = a[i + shift]
                    if x.isBlank && y.isBlank { continue }
                    informative += 1
                    if same(x, y) { matches += 1 }
                }
                guard matches >= max(3, min(8, (limit - shift) / 4)), Double(matches) >= Double(informative) * 0.8 else { continue }
                if best == nil || matches > best!.matches { best = (shift, matches) }
            }
            return best.map { ($0.shift, changedRows) }
        }
        guard let found = findShift(limit: n - looseBottom) ?? findShift(limit: n - strictBottom) else {
            // 找不到位移：只有一小块变了（不到整帧的 15%，比如标题栏变色、转圈图标）算没变；大部分都变了才是滚太快对不上。
            return strictChanged.count * 100 <= n * 15 ? .unchanged : nil
        }
        let shift = found.shift
        let top = found.rows.first { $0 < n - shift && !b[$0].isBlank && same(b[$0], a[$0 + shift]) } ?? 0
        // 底栏：从最底下往上，基本没变、又不是跟着滚上来的内容的行。底栏边上有一两块在变也认得出；
        // 多认进几行空白不要紧（那几行最后从最新一帧取），少认了才会把底栏当新内容一遍遍接上去。
        var footer = strictBottom
        while footer < n {
            let i = n - 1 - footer
            guard mostlySame(b[i], a[i]) else { break }
            if i + shift < n, !b[i].isBlank, same(b[i], a[i + shift]) { break }
            footer += 1
        }
        // 再按位移算一遍：跟着滚上来、能对上的最低一行下面，紧接着是刚滚出来的 shift 行新内容，再往下才是底栏。
        // 底栏最上面几行跟着内容变（滚动区边缘的过渡效果）时，上面那条规则会少认，这里补回来；碰到空白行只会多认。
        if let lowest = found.rows.last(where: { $0 < n - shift && !b[$0].isBlank && same(b[$0], a[$0 + shift]) }) {
            footer = max(footer, n - lowest - shift - 1)
        }
        guard footer < n - shift else { return nil }
        return .moved(shift: shift, top: top, bottom: footer)
    }
}
