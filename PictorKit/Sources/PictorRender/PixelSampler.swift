import CoreGraphics
import Foundation
import PictorCore

/// 把图读成 RGBA 像素（左上原点，一行接一行）：取色、两张图对比都从这里读。
public enum PixelReader {
    public static func pixels(_ image: CGImage) -> PixelBuffer? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? PixelBuffer(width: width, height: height, bytes: bytes) : nil
    }
}

extension PixelBuffer {
    /// (x, y) 像素的颜色；出界的按最近的边上算，图是空的返回 nil。半透明的像素换算回原来的颜色。
    public func color(x: Int, y: Int) -> RGB8? {
        guard width > 0, height > 0 else { return nil }
        let cx = min(max(0, x), width - 1), cy = min(max(0, y), height - 1)
        let i = (cy * width + cx) * 4
        let a = Int(bytes[i + 3])
        guard a > 0 else { return RGB8(r: 0, g: 0, b: 0) }
        func channel(_ v: UInt8) -> Int { min(255, (Int(v) * 255 + a / 2) / a) }
        return RGB8(r: channel(bytes[i]), g: channel(bytes[i + 1]), b: channel(bytes[i + 2]))
    }
}

/// 两张图的差异图：逐像素比（PictorCore 的 PixelDiff，按左上角对齐），不同的像素画成红色，其余透明。
public enum ImageDiff {
    public struct Result: Sendable {
        /// 不同的像素占多少（0 到 1）。
        public let ratio: Double
        public let mask: CGImage
    }

    public static func compare(_ a: CGImage, _ b: CGImage) -> Result? {
        guard let pa = PixelReader.pixels(a), let pb = PixelReader.pixels(b) else { return nil }
        let diff = PixelDiff.compare(pa, pb)
        var bytes = [UInt8](repeating: 0, count: diff.width * diff.height * 4)
        for (index, different) in diff.mask.enumerated() where different {
            bytes[index * 4] = 255
            bytes[index * 4 + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let mask = CGImage(width: diff.width, height: diff.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                 bytesPerRow: diff.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return Result(ratio: diff.ratio, mask: mask)
    }
}
