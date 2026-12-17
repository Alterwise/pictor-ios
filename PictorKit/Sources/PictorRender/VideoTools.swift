import AVFoundation
import CoreGraphics
import ImageIO
import PictorCore
import UniformTypeIdentifiers

/// 录屏的后续处理：剪头尾、转 GIF、取缩略图。只用 AVFoundation 和 ImageIO。
public enum VideoTools {
    public enum Failure: Error, Equatable {
        case noVideo, cannotWrite, cannotExport
    }

    /// 视频的时长（秒）和摆正以后的像素大小（竖着录的视频，原始画面可能是横的加一个旋转）。
    public static func info(_ url: URL) async throws -> (duration: Double, size: CGSize) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let box = CGRect(origin: .zero, size: natural).applying(transform)
        return (try await asset.load(.duration).seconds, CGSize(width: abs(box.width), height: abs(box.height)))
    }

    /// 从头到尾均匀取 count 张小图，放在剪头尾的时间条上。
    public static func thumbnails(_ url: URL, count: Int, maxSide: CGFloat) async -> [CGImage] {
        guard count > 0, let info = try? await info(url), info.duration > 0 else { return [] }
        let generator = makeGenerator(url, maxSize: CGSize(width: maxSide, height: maxSide))
        var images: [CGImage] = []
        for i in 0..<count {
            let time = info.duration * (Double(i) + 0.5) / Double(count)
            if let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image {
                images.append(image)
            }
        }
        return images
    }

    /// 把 range（秒）这一段转成 GIF，无限循环。取帧计划用 PictorCore 的 GifPlan，和 Mac 版一样总长不会走样。
    /// progress 是 0 到 1；任务被取消就删掉没写完的文件并抛出。
    public static func makeGIF(from video: URL, range: ClosedRange<Double>, fps: Int, maxSide: Int, to output: URL,
                               progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let info = try await info(video)
        let start = min(max(0, range.lowerBound), info.duration)
        let end = min(max(start, range.upperBound), info.duration)
        let plan = GifPlan.make(duration: end - start, fps: fps, sourceWidth: Int(info.size.width.rounded()),
                                sourceHeight: Int(info.size.height.rounded()), maxSide: maxSide)
        let generator = makeGenerator(video, maxSize: CGSize(width: plan.width, height: plan.height))
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString,
                                                                plan.frameTimes.count, nil) else { throw Failure.cannotWrite }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        var previous: CGImage?
        var added = 0
        for (index, time) in plan.frameTimes.enumerated() {
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: output)
                throw CancellationError()
            }
            let moment = CMTime(seconds: start + time, preferredTimescale: 600)
            if let image = (try? await generator.image(at: moment).image) ?? previous {
                previous = image
                let delay = Double(plan.delays[index]) / 100
                CGImageDestinationAddImage(destination, image, [
                    kCGImagePropertyGIFDictionary: [
                        kCGImagePropertyGIFDelayTime: delay,
                        kCGImagePropertyGIFUnclampedDelayTime: delay,
                    ],
                ] as CFDictionary)
                added += 1
            }
            progress(Double(index + 1) / Double(plan.frameTimes.count))
        }
        guard added > 0, CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: output)
            throw Failure.cannotWrite
        }
    }

    /// 剪掉头尾另存一份 MP4。先试不重新编码（快、不掉画质），系统不支持再按最高质量重新编码。
    public static func trim(_ video: URL, range: ClosedRange<Double>, to output: URL) async throws {
        let asset = AVURLAsset(url: video)
        let duration = try await asset.load(.duration).seconds
        let start = min(max(0, range.lowerBound), duration), end = min(max(start, range.upperBound), duration)
        let timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                    end: CMTime(seconds: end, preferredTimescale: 600))
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            session.timeRange = timeRange
            do {
                try await session.export(to: output, as: .mp4)
                return
            } catch {
                try? FileManager.default.removeItem(at: output)
                if error is CancellationError { throw error }
            }
        }
        throw Failure.cannotExport
    }

    private static func makeGenerator(_ url: URL, maxSize: CGSize) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        return generator
    }
}

/// 小图：小组件、历史列表用。
public enum ImageFiles {
    /// 读图；给了 maxPixel 就按最长边缩小着读，不用把整张大图解开。
    public static func load(_ url: URL, maxPixel: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        guard let maxPixel else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary)
    }

    /// 缩小成 JPEG。特别长的图（拼出来的长图）只取最上面一截，不然缩成一条线看不清。
    public static func thumbnailJPEG(_ image: CGImage, maxPixel: Int = 480, maxAspect: CGFloat = 2.2) -> Data? {
        var source = image
        let limit = Int(CGFloat(image.width) * maxAspect)
        if image.height > limit, let top = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: limit)) {
            source = top
        }
        let k = min(1, CGFloat(maxPixel) / CGFloat(max(source.width, source.height)))
        let width = max(1, Int((CGFloat(source.width) * k).rounded())), height = max(1, Int((CGFloat(source.height) * k).rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
