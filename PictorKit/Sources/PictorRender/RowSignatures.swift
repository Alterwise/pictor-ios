import Foundation
import PictorCore

/// 长截图每一行的特征：把一行（不含右边会动的滚动条）切成 128 块，每块的平均亮度。
/// 块平均能抹掉截图里常见的 1～2 级颜色抖动，128 块又细到能分出只差一个数字的两行。整行亮度都差不多的算纯色行。
public enum RowSignatures {
    public static let blocks = 128

    /// base 指向 BGRA 像素（每像素 4 字节，小端：B、G、R、A）。
    public static func make(base: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int, ignoreRight: Int) -> [RowSignature] {
        let used = max(blocks, width - ignoreRight)
        var sums = [Int](repeating: 0, count: blocks)
        var counts = [Int](repeating: 0, count: blocks)
        for x in 0..<used { counts[x * blocks / used] += 1 }
        var result: [RowSignature] = []
        result.reserveCapacity(height)
        for y in 0..<height {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for i in 0..<blocks { sums[i] = 0 }
            for x in 0..<used {
                let p = row + x * 4
                // 亮度 ≈ 0.30 R + 0.59 G + 0.11 B
                sums[x * blocks / used] += (Int(p[2]) * 77 + Int(p[1]) * 150 + Int(p[0]) * 29) >> 8
            }
            var values = [UInt8](repeating: 0, count: blocks)
            var low = 255, high = 0
            for i in 0..<blocks {
                let mean = sums[i] / max(1, counts[i])
                values[i] = UInt8(mean)
                low = min(low, mean)
                high = max(high, mean)
            }
            result.append(high - low <= 1 ? .blank : RowSignature(values))
        }
        return result
    }
}
