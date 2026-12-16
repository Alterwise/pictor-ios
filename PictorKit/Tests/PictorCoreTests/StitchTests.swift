import PictorCore
import Testing

/// 人工构造的帧：一张「长页面」每行一个不同的指纹，屏幕上看到的是从 offset 开始的一段，
/// 可选顶上、底下各有几行固定不动的栏。
private struct FakePage {
    let body: [UInt64]
    let header: [UInt64]
    let footer: [UInt64]
    let visibleBody: Int

    init(length: Int, visibleBody: Int, header: Int = 0, footer: Int = 0) {
        body = (0..<length).map { UInt64(1000 + $0) }
        self.header = (0..<header).map { UInt64(10 + $0) }
        self.footer = (0..<footer).map { UInt64(500 + $0) }
        self.visibleBody = visibleBody
    }

    func frame(at offset: Int) -> [UInt64] {
        header + Array(body[offset..<(offset + visibleBody)]) + footer
    }

    /// 从开头滚到 offset 之后，应该拼出来的长图。
    func expected(through offset: Int) -> [UInt64] {
        header + Array(body[0..<(offset + visibleBody)]) + footer
    }
}

private func rows(_ plan: StitchPlan, frames: [[UInt64]]) -> [UInt64] {
    plan.segments.flatMap { Array(frames[$0.frame][$0.rows]) }
}

struct ScrollStitcherTests {
    @Test func knownShiftsAreStitchedInOrder() {
        let page = FakePage(length: 400, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100)
        let offsets = [0, 30, 55, 100, 160]
        var frames: [[UInt64]] = []
        var results: [ScrollStitcher.Result] = []
        for offset in offsets {
            frames.append(page.frame(at: offset))
            results.append(stitcher.add(frames.last!))
        }
        #expect(results == [.first, .appended(rows: 30), .appended(rows: 25), .appended(rows: 45), .appended(rows: 60)])
        #expect(stitcher.height == 260)
        #expect(rows(stitcher.plan, frames: frames) == page.expected(through: 160))
    }

    @Test func fixedHeaderAndFooterAppearOnce() {
        let page = FakePage(length: 300, visibleBody: 80, header: 12, footer: 8)
        var stitcher = ScrollStitcher(frameHeight: 100)
        var frames: [[UInt64]] = []
        for offset in [0, 20, 50, 90] {
            frames.append(page.frame(at: offset))
            _ = stitcher.add(frames.last!)
        }
        #expect(stitcher.header == 12)
        #expect(stitcher.footer == 8)
        #expect(stitcher.height == 12 + 170 + 8)
        #expect(rows(stitcher.plan, frames: frames) == page.expected(through: 90))
    }

    @Test func headerWithAChangingBandStillStitches() {
        // 顶栏 12 行里第 3～5 行在两帧之间变了（比如窗口标题栏从不活跃变成活跃），中间内容照样能对上。
        let page = FakePage(length: 300, visibleBody: 80, header: 12, footer: 8)
        var stitcher = ScrollStitcher(frameHeight: 100)
        var first = page.frame(at: 0)
        for i in 3...5 { first[i] = UInt64(900 + i) }
        var frames = [first]
        _ = stitcher.add(first)
        frames.append(page.frame(at: 25))
        #expect(stitcher.add(frames[1]) == .appended(rows: 25))
        frames.append(page.frame(at: 60))
        #expect(stitcher.add(frames[2]) == .appended(rows: 35))
        #expect(stitcher.footer == 8)
        var expected = page.expected(through: 60)
        for i in 3...5 { expected[i] = UInt64(900 + i) }
        #expect(rows(stitcher.plan, frames: frames) == expected)
    }

    @Test func tinyChangeCountsAsUnchanged() {
        // 只有一行变了（光标闪烁）：不算滚动，也不报对不上。
        let page = FakePage(length: 200, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100)
        _ = stitcher.add(page.frame(at: 0))
        var blink = page.frame(at: 0)
        blink[50] = 7
        #expect(stitcher.add(blink) == .unchanged)
    }

    @Test func localChangeWithoutScrollingIsNotAMismatch() {
        // 没滚动，只有顶上 10 行变了（窗口切到前台、标题栏变色）：算没变，不提示「对不上」。
        let page = FakePage(length: 200, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100)
        _ = stitcher.add(page.frame(at: 0))
        var changed = page.frame(at: 0)
        for i in 0..<10 { changed[i] = UInt64(5000 + i) }
        #expect(stitcher.add(changed) == .unchanged)
        // 之后照常滚动、照常拼。
        #expect(stitcher.add(page.frame(at: 30)) == .appended(rows: 30))
    }

    @Test func flickerInTheFirstFrameIsDropped() {
        // 第一帧边上一闪而过的东西（比如刚出现的框线），下一帧就没了：基准换成干净的那一帧，后面照常拼，长图里也没有那一闪。
        let page = FakePage(length: 300, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100)
        var flicker = page.frame(at: 0)
        for i in 90..<98 { flicker[i] = UInt64(7000 + i) }
        var frames = [flicker]
        #expect(stitcher.add(flicker) == .first)
        frames.append(page.frame(at: 0))
        #expect(stitcher.add(frames[1]) == .unchanged)
        #expect(stitcher.referenceIndex == 1)
        frames.append(page.frame(at: 40))
        #expect(stitcher.add(frames[2]) == .appended(rows: 40))
        #expect(rows(stitcher.plan, frames: frames) == page.expected(through: 40))
    }

    @Test func sameFrameAddsNothing() {
        let page = FakePage(length: 200, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100)
        _ = stitcher.add(page.frame(at: 0))
        #expect(stitcher.add(page.frame(at: 0)) == .unchanged)
        #expect(stitcher.height == 100)
    }

    @Test func jumpBiggerThanTheViewIsAMismatch() {
        let page = FakePage(length: 400, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100)
        var frames = [page.frame(at: 0)]
        _ = stitcher.add(frames[0])
        // 一下滚了 150 行，两帧没有重叠：报「对不上」，不拼。
        #expect(stitcher.add(page.frame(at: 150)) == .mismatch)
        #expect(stitcher.height == 100)
        // 滚回能接上的位置后继续拼，结果仍然正确。
        frames.append(page.frame(at: 0))
        frames.append(page.frame(at: 60))
        #expect(stitcher.add(frames[2]) == .appended(rows: 60))
        let plan = stitcher.plan
        #expect(plan.segments.allSatisfy { $0.frame != 1 })
        #expect(rows(plan, frames: frames) == page.expected(through: 60))
    }

    @Test func blankRowsDoNotDecideTheShift() {
        // 中间一大段纯色（指纹 0）：只靠有内容的行定位移。
        var body = (0..<300).map { UInt64(1000 + $0) }
        for i in 40..<90 { body[i] = 0 }
        let frame = { (offset: Int) in Array(body[offset..<(offset + 100)]) }
        var stitcher = ScrollStitcher(frameHeight: 100)
        var frames = [frame(0)]
        _ = stitcher.add(frames[0])
        frames.append(frame(35))
        #expect(stitcher.add(frames[1]) == .appended(rows: 35))
        #expect(rows(stitcher.plan, frames: frames) == Array(body[0..<135]))
    }

    @Test func stopsGrowingAtTheLimit() {
        let page = FakePage(length: 400, visibleBody: 100)
        var stitcher = ScrollStitcher(frameHeight: 100, maxHeight: 150)
        _ = stitcher.add(page.frame(at: 0))
        #expect(stitcher.add(page.frame(at: 30)) == .appended(rows: 30))
        #expect(stitcher.add(page.frame(at: 80)) == .reachedLimit)
        #expect(stitcher.height == 130)
    }
}

struct RowSignatureTests {
    @Test func smallDifferencesStillCountAsTheSameRow() {
        let row = RowSignature([10, 200, 30])
        #expect(row.similar(to: RowSignature([12, 198, 31]), tolerance: 4))
        #expect(!row.similar(to: RowSignature([10, 200, 41]), tolerance: 4))
        #expect(RowSignature.blank.similar(to: .blank, tolerance: 0))
        #expect(!RowSignature.blank.similar(to: row, tolerance: 255))
    }
}

struct NoisyStitchTests {
    /// 一张长页面：每行 16 块亮度，伪随机生成、各行不同。
    private func page(_ length: Int) -> [[UInt8]] {
        var rows: [[UInt8]] = []
        for i in 0..<length {
            var values: [UInt8] = []
            for k in 0..<16 {
                // 伪随机：每行每块都不一样，不会隔几行就重复。
                var x = UInt64(i * 16 + k) &* 0x9E37_79B9_7F4A_7C15
                x ^= x >> 29
                values.append(UInt8(x % 200 + 20))
            }
            rows.append(values)
        }
        return rows
    }

    @Test func colorJitterDoesNotBreakStitching() {
        // 每一帧的每块亮度都有 ±2 的抖动（真实截图里常见），容差 4 时照样拼对。
        let body = page(300)
        func frame(_ offset: Int, noise: Int) -> [RowSignature] {
            var rows: [RowSignature] = []
            for r in 0..<80 {
                var values: [UInt8] = []
                for (k, v) in body[offset + r].enumerated() {
                    let jitter: Int = (r + k + noise) % 5 - 2
                    values.append(UInt8(Int(v) + jitter))
                }
                rows.append(RowSignature(values))
            }
            return rows
        }
        var stitcher = ScrollStitcher(frameHeight: 80, tolerance: 4)
        #expect(stitcher.add(frame(0, noise: 0)) == .first)
        #expect(stitcher.add(frame(0, noise: 1)) == .unchanged)
        #expect(stitcher.add(frame(30, noise: 2)) == .appended(rows: 30))
        #expect(stitcher.add(frame(70, noise: 3)) == .appended(rows: 40))
        #expect(stitcher.height == 150)
    }

    @Test func repeatingLayoutUsesTheRowsThatDiffer() {
        // 版式每 8 行重复一次，只有第 3 块（「行号」）每 8 行变一次：位移要认准 24，不能错成 16 或 32。
        var body: [RowSignature] = []
        for i in 0..<200 {
            let line = UInt8(i % 8 * 25), number = UInt8(i / 8 * 13 % 256)
            body.append(RowSignature([line, 100, number]))
        }
        var stitcher = ScrollStitcher(frameHeight: 60, tolerance: 4)
        _ = stitcher.add(Array(body[0..<60]))
        #expect(stitcher.add(Array(body[24..<84])) == .appended(rows: 24))
    }
}

struct FooterCornerTests {
    @Test func footerWithAChangingCornerIsStillAFooter() {
        // 底栏两端是圆角，露出会动的桌面：底栏最底下一行每帧边上一块都在变。照样认成底栏，长图里只出现一次。
        var body: [RowSignature] = []
        for i in 0..<300 {
            var values: [UInt8] = []
            for k in 0..<16 {
                var x = UInt64(i * 16 + k) &* 0x9E37_79B9_7F4A_7C15
                x ^= x >> 29
                values.append(UInt8(x % 200 + 20))
            }
            body.append(RowSignature(values))
        }
        func footer(_ frame: Int) -> [RowSignature] {
            (0..<10).map { r in
                var values = [UInt8](repeating: 150, count: 16)
                values[5] = UInt8(60 + r)
                if r == 9 { values[0] = UInt8((frame * 53) % 256) }
                return RowSignature(values)
            }
        }
        func frame(_ offset: Int, _ index: Int) -> [RowSignature] { Array(body[offset..<(offset + 60)]) + footer(index) }
        var stitcher = ScrollStitcher(frameHeight: 70, tolerance: 4)
        _ = stitcher.add(frame(0, 0))
        #expect(stitcher.add(frame(20, 1)) == .appended(rows: 20))
        #expect(stitcher.add(frame(45, 2)) == .appended(rows: 25))
        #expect(stitcher.footer == 10)
        #expect(stitcher.height == 60 + 45 + 10)
    }

    @Test func footerWhoseTopEdgeFollowsTheContent() {
        // 底栏最上面 3 行会跟着上面滚动的内容变（系统给滚动区边缘加的过渡效果）：照样认出 10 行底栏，不把它的边一段段接进长图。
        var body: [RowSignature] = []
        for i in 0..<300 {
            var values: [UInt8] = []
            for k in 0..<16 {
                var x = UInt64(i * 16 + k) &* 0x9E37_79B9_7F4A_7C15
                x ^= x >> 29
                values.append(UInt8(x % 200 + 20))
            }
            body.append(RowSignature(values))
        }
        func frame(_ offset: Int) -> [RowSignature] {
            let content = Array(body[offset..<(offset + 60)])
            let footer = (0..<10).map { r -> RowSignature in
                if r < 3 { return RowSignature(body[offset + 59].values.map { $0 / 2 + 60 }) }
                var values = [UInt8](repeating: 150, count: 16)
                values[5] = UInt8(60 + r)
                return RowSignature(values)
            }
            return content + footer
        }
        var stitcher = ScrollStitcher(frameHeight: 70, tolerance: 4)
        _ = stitcher.add(frame(0))
        #expect(stitcher.add(frame(20)) == .appended(rows: 20))
        #expect(stitcher.add(frame(45)) == .appended(rows: 25))
        #expect(stitcher.footer == 10)
    }
}

/// 鼠标移进选区后，网页把鼠标下那条消息整块垫上浅灰底（悬停高亮）：第一帧是白底，后面每行都整体暗了几级。
/// 从截图工具条转长截图时第一帧鼠标还在工具条上，最容易碰到。
struct HoverHighlightTests {
    /// 每行 32 块；块里文字占的比例不同，底色变暗时块越「空」暗得越多。
    static func page(_ count: Int) -> [[UInt8]] {
        (0..<count).map { i in
            (0..<32).map { k in
                var x = UInt64(i * 32 + k + 1) &* 0x9E37_79B9_7F4A_7C15
                x ^= x >> 31
                return UInt8(150 + x % 100)
            }
        }
    }

    /// 底色暗 shade 级：纯底色的块暗 shade，文字多的块暗得少一些。
    static func tinted(_ row: [UInt8], by shade: Int) -> RowSignature {
        RowSignature(row.map { v in UInt8(max(0, Int(v) - shade * (Int(v) - 100) / 155)) })
    }

    @Test func pageTurningGreyAfterTheFirstFrameStillStitches() {
        let page = Self.page(400)
        func frame(_ offset: Int, shade: Int) -> [RowSignature] {
            page[offset..<(offset + 80)].map { shade == 0 ? RowSignature($0) : Self.tinted($0, by: shade) }
        }
        var stitcher = ScrollStitcher(frameHeight: 80, tolerance: 6)
        #expect(stitcher.add(frame(0, shade: 0)) == .first)
        // 鼠标移进来、还没滚：只是变灰，算没变
        #expect(stitcher.add(frame(0, shade: 12)) == .unchanged)
        #expect(stitcher.add(frame(20, shade: 12)) == .appended(rows: 20))
        #expect(stitcher.add(frame(50, shade: 12)) == .appended(rows: 30))
        #expect(stitcher.height == 130)
    }

    @Test func scrollingWhileTheHighlightAppearsStillStitches() {
        let page = Self.page(400)
        var stitcher = ScrollStitcher(frameHeight: 80, tolerance: 6)
        _ = stitcher.add(page[0..<80].map { RowSignature($0) })
        #expect(stitcher.add(page[25..<105].map { Self.tinted($0, by: 10) }) == .appended(rows: 25))
    }

    @Test func rowsShiftedTogetherAreStillTheSameRow() {
        let a = RowSignature([200, 180, 160, 220])
        #expect(a.similar(to: RowSignature([190, 171, 151, 210]), tolerance: 6))
        // 整体偏得太多（不是同一行，比如换了颜色的栏）
        #expect(!a.similar(to: RowSignature([150, 130, 110, 170]), tolerance: 6))
        // 各块差得不一样：不是同一行
        #expect(!a.similar(to: RowSignature([200, 160, 160, 240]), tolerance: 6))
    }

    @Test func aDifferentPageIsStillAMismatch() {
        let page = Self.page(400)
        let other = Self.page(800).suffix(400).map { $0 }
        var stitcher = ScrollStitcher(frameHeight: 80, tolerance: 6)
        _ = stitcher.add(page[0..<80].map { RowSignature($0) })
        #expect(stitcher.add(other[0..<80].map { Self.tinted($0, by: 10) }) == .mismatch)
    }
}
