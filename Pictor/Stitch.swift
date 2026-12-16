import PictorCore
import PictorRender
import SwiftUI

/// 拼长图：几张有重叠的截图（按顺序）→ 一张长图。对齐、去掉重复的顶栏底栏都用 PictorCore 的 ScrollStitcher（和 Mac 滚动长截图同一套）。
enum StitchBuilder {
    struct Result {
        let image: CGImage?
        /// 对不上、没接进去的是第几张（从 1 数）。
        let skipped: [Int]
    }

    static func stitch(_ images: [CGImage]) -> Result {
        guard let first = images.first else { return Result(image: nil, skipped: []) }
        let width = first.width
        // 宽度不同的按第一张的宽度等比缩放。
        let frames = images.compactMap { bgra($0, width: width) }
        guard frames.count == images.count else { return Result(image: nil, skipped: []) }
        var stitcher = ScrollStitcher(frameHeight: frames.map(\.height).min() ?? first.height, tolerance: 6)
        var skipped: [Int] = []
        for (i, frame) in frames.enumerated() {
            let height = stitcher.frameHeight
            let rows = frame.data.withUnsafeBytes { raw in
                RowSignatures.make(base: raw.baseAddress!, width: width, height: height, bytesPerRow: width * 4, ignoreRight: 0)
            }
            if case .mismatch = stitcher.add(rows) { skipped.append(i + 1) }
        }
        let plan = stitcher.plan
        guard plan.height > 0,
              let ctx = CGContext(data: nil, width: width, height: plan.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return Result(image: nil, skipped: skipped)
        }
        var y = 0
        for segment in plan.segments {
            let frame = frames[segment.frame]
            if let piece = frame.image.cropping(to: CGRect(x: 0, y: segment.rows.lowerBound, width: width,
                                                           height: segment.rows.count)) {
                // CGContext 是左下原点：从上往下排。
                ctx.draw(piece, in: CGRect(x: 0, y: plan.height - y - segment.rows.count, width: width,
                                           height: segment.rows.count))
            }
            y += segment.rows.count
        }
        return Result(image: ctx.makeImage(), skipped: skipped)
    }

    private struct Frame {
        let image: CGImage
        let data: [UInt8]
        let height: Int
    }

    /// 画成 BGRA（小端）像素，RowSignatures 要这个格式。
    private static func bgra(_ image: CGImage, width: Int) -> Frame? {
        let height = Int((CGFloat(image.height) * CGFloat(width) / CGFloat(image.width)).rounded())
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let made: CGImage? = data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: info) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return ctx.makeImage()
        }
        guard let made else { return nil }
        return Frame(image: made, data: data, height: height)
    }
}

/// 拼长图的结果页：预览长图，可以拿去标注、存相册、分享。
struct StitchView: View {
    let images: [CGImage]
    let onEdit: (CGImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var result: StitchBuilder.Result?

    var body: some View {
        NavigationStack {
            Group {
                if let result, let image = result.image {
                    VStack(spacing: 0) {
                        if !result.skipped.isEmpty {
                            Text(t("第 \(result.skipped.map(String.init).joined(separator: "、")) 张和前一张对不上，没拼进去：截图之间要有重叠，按从上到下的顺序选",
                                   "Couldn't line up image \(result.skipped.map(String.init).joined(separator: ", ")); screenshots need to overlap and be picked top to bottom"))
                                .font(.footnote).foregroundStyle(.orange).padding(10)
                        }
                        ScrollView {
                            Image(decorative: image, scale: 1).resizable().scaledToFit().padding(12)
                        }
                        .background(Color(.secondarySystemBackground))
                        Text("\(image.width) × \(image.height) px").font(.caption).foregroundStyle(.secondary).padding(6)
                    }
                } else if result != nil {
                    ContentUnavailableView(t("拼不起来", "Couldn't stitch"), systemImage: "rectangle.split.1x2",
                                           description: Text(t("截图之间要有重叠，按从上到下的顺序选", "Screenshots need to overlap, picked top to bottom")))
                } else {
                    ProgressView(t("正在拼接…", "Stitching…"))
                }
            }
            .navigationTitle(t("拼长图", "Stitch"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("关闭", "Close")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("去标注", "Edit")) { if let image = result?.image { onEdit(image) } }
                        .bold().disabled(result?.image == nil)
                }
            }
        }
        .task {
            let images = images
            result = await Task.detached(priority: .userInitiated) { StitchBuilder.stitch(images) }.value
        }
    }
}
