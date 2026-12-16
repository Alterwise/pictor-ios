import CoreGraphics
import Foundation

// MARK: - 美化

/// 美化输出的比例。rawValue 用来存设置。
public enum AspectRatio: String, CaseIterable, Codable, Sendable {
    case auto, wide, standard, square

    /// 宽比高；auto 为 nil。
    public var value: CGFloat? {
        switch self {
        case .auto: return nil
        case .wide: return 16.0 / 9.0
        case .standard: return 4.0 / 3.0
        case .square: return 1
        }
    }
}

/// 美化的画布：图片加四周留白，再按比例补足短的一边，图片居中。单位是像素。
public struct BeautifyLayout: Equatable, Sendable {
    public var canvas: CGSize
    public var image: CGRect

    public static let maxPadding: CGFloat = 200

    public static func make(content: CGSize, padding: CGFloat, ratio: AspectRatio) -> BeautifyLayout {
        let pad = min(max(0, padding), maxPadding).rounded()
        var width = content.width + pad * 2
        var height = content.height + pad * 2
        if let target = ratio.value {
            if width / height > target {
                height = (width / target - 1e-6).rounded(.up)
            } else {
                width = (height * target - 1e-6).rounded(.up)
            }
        }
        let x = ((width - content.width) / 2).rounded()
        let y = ((height - content.height) / 2).rounded()
        return BeautifyLayout(canvas: CGSize(width: width, height: height),
                              image: CGRect(x: x, y: y, width: content.width, height: content.height))
    }
}

// MARK: - 带壳

/// 四种自己画的通用外壳：Mac 窗口、浏览器、笔记本、手机。都是线条和色块，不像任何具体品牌型号。
public enum DeviceFrame: String, CaseIterable, Codable, Sendable {
    case macWindow, browser, laptop, phone
}

/// 外壳的排版：整个外壳多大、截图放在哪（左上原点，像素）。外壳按截图的大小长出来，截图不缩放。
public struct DeviceFrameLayout: Equatable, Sendable {
    public var size: CGSize
    public var screen: CGRect
    /// 外壳外轮廓的圆角（像素）。
    public var cornerRadius: CGFloat
    /// Mac 窗口、浏览器顶上的栏高；笔记本是底座高度。
    public var barHeight: CGFloat

    public static func make(_ kind: DeviceFrame, content: CGSize, scale: CGFloat) -> DeviceFrameLayout {
        let w = content.width, h = content.height
        switch kind {
        case .macWindow:
            let bar = (28 * scale).rounded()
            return DeviceFrameLayout(size: CGSize(width: w, height: h + bar), screen: CGRect(x: 0, y: bar, width: w, height: h),
                                     cornerRadius: (10 * scale).rounded(), barHeight: bar)
        case .browser:
            let bar = (64 * scale).rounded()
            return DeviceFrameLayout(size: CGSize(width: w, height: h + bar), screen: CGRect(x: 0, y: bar, width: w, height: h),
                                     cornerRadius: (10 * scale).rounded(), barHeight: bar)
        case .laptop:
            let bezel = (w * 0.03).rounded()
            let top = (bezel * 1.5).rounded()
            let lidWidth = w + bezel * 2
            let lidHeight = h + bezel + top
            let baseHeight = (lidWidth * 0.045).rounded()
            let baseWidth = (lidWidth * 1.14).rounded()
            let x = ((baseWidth - lidWidth) / 2).rounded() + bezel
            return DeviceFrameLayout(size: CGSize(width: baseWidth, height: lidHeight + baseHeight),
                                     screen: CGRect(x: x, y: top, width: w, height: h),
                                     cornerRadius: (bezel * 0.8).rounded(), barHeight: baseHeight)
        case .phone:
            let bezel = (min(w, h) * 0.05).rounded()
            return DeviceFrameLayout(size: CGSize(width: w + bezel * 2, height: h + bezel * 2),
                                     screen: CGRect(x: bezel, y: bezel, width: w, height: h),
                                     cornerRadius: (min(w, h) * 0.14).rounded() + bezel, barHeight: 0)
        }
    }
}

// MARK: - 对比

/// 一块 RGBA 像素（每像素 4 字节，一行接一行）。
public struct PixelBuffer: Sendable {
    public let width: Int
    public let height: Int
    public let bytes: [UInt8]

    public init(width: Int, height: Int, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.bytes = bytes
    }
}

/// 两张图的差异：按左上角对齐，合起来的大小里每个像素一个「不同」标记。
public struct PixelDiffResult: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var mask: [Bool]
    public var differing: Int
    public var ratio: Double { width * height == 0 ? 0 : Double(differing) / Double(width * height) }
}

public enum PixelDiff {
    /// 任一通道差超过 tolerance 算不同；只在一张图里有的像素算不同，两张都没有的不算。
    public static func compare(_ a: PixelBuffer, _ b: PixelBuffer, tolerance: UInt8 = 8) -> PixelDiffResult {
        let width = max(a.width, b.width), height = max(a.height, b.height)
        var mask = [Bool](repeating: false, count: width * height)
        var differing = 0
        let limit = Int(tolerance)
        for y in 0..<height {
            for x in 0..<width {
                let inA = x < a.width && y < a.height
                let inB = x < b.width && y < b.height
                var different = inA != inB
                if inA && inB {
                    let i = (y * a.width + x) * 4, j = (y * b.width + x) * 4
                    for c in 0..<4 where abs(Int(a.bytes[i + c]) - Int(b.bytes[j + c])) > limit {
                        different = true
                        break
                    }
                }
                if different {
                    mask[y * width + x] = true
                    differing += 1
                }
            }
        }
        return PixelDiffResult(width: width, height: height, mask: mask, differing: differing)
    }
}
