import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import PictorCore
import Testing
@testable import PictorRender

/// 取色、两张图的差异、录屏剪头尾和转 GIF、小图。
struct MediaTests {
    /// 左半边 left、右半边 right 两种颜色的图（0 到 1 的 RGB）。
    private func split(_ w: Int, _ h: Int, left: [CGFloat], right: [CGFloat]) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: left[0], green: left[1], blue: left[2], alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
        ctx.setFillColor(CGColor(srgbRed: right[0], green: right[1], blue: right[2], alpha: 1))
        ctx.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
        return ctx.makeImage()!
    }

    private func temporaryFile(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("pictor-tests-" + UUID().uuidString + "." + ext)
    }

    @Test func samplerReadsPixelsAndClampsToTheEdge() throws {
        let buffer = try #require(PixelReader.pixels(split(10, 4, left: [1, 0, 0], right: [0, 0, 1])))
        #expect(buffer.color(x: 0, y: 0) == RGB8(r: 255, g: 0, b: 0))
        #expect(buffer.color(x: 4, y: 3) == RGB8(r: 255, g: 0, b: 0))
        #expect(buffer.color(x: 5, y: 0) == RGB8(r: 0, g: 0, b: 255))
        #expect(buffer.color(x: 99, y: -5) == RGB8(r: 0, g: 0, b: 255))
    }

    @Test func differenceMaskMarksOnlyChangedPixels() throws {
        let a = split(10, 4, left: [1, 1, 1], right: [1, 1, 1])
        let b = split(10, 4, left: [1, 1, 1], right: [0, 0, 0])
        let result = try #require(ImageDiff.compare(a, b))
        #expect(result.ratio == 0.5)
        let mask = try #require(PixelReader.pixels(result.mask))
        #expect(mask.bytes[3] == 0)
        #expect(Array(mask.bytes[(9 * 4)..<(9 * 4 + 4)]) == [255, 0, 0, 255])
        #expect(ImageDiff.compare(a, a)?.ratio == 0)
    }

    @Test func longImageThumbnailKeepsTheTopReadable() throws {
        let long = split(100, 2000, left: [1, 0, 0], right: [1, 0, 0])
        let data = try #require(ImageFiles.thumbnailJPEG(long, maxPixel: 110))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let small = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(small.width == 50)
        #expect(small.height == 110)
    }

    @Test func videoBecomesGIFAndTrimmedVideo() async throws {
        let video = temporaryFile("mp4"), gif = temporaryFile("gif"), cut = temporaryFile("mp4")
        defer { for url in [video, gif, cut] { try? FileManager.default.removeItem(at: url) } }
        // 2 秒、每秒 10 帧、160 × 320 的竖视频。
        try await writeVideo(to: video, frames: 20, fps: 10, width: 160, height: 320)
        let info = try await VideoTools.info(video)
        #expect(abs(info.duration - 2) < 0.15)
        #expect(info.size == CGSize(width: 160, height: 320))

        try await VideoTools.makeGIF(from: video, range: 0.5...1.5, fps: 10, maxSide: 160, to: gif)
        let source = try #require(CGImageSourceCreateWithURL(gif as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == 10)
        let frame = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(frame.width == 80)
        #expect(frame.height == 160)

        try await VideoTools.trim(video, range: 0.5...1.5, to: cut)
        let trimmed = try await VideoTools.info(cut)
        #expect(abs(trimmed.duration - 1) < 0.2)
        #expect(await VideoTools.thumbnails(video, count: 4, maxSide: 60).count == 4)
    }

    private func writeVideo(to url: URL, frames: Int, fps: Int32, width: Int, height: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels)!, Int32(i * 10), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: fps))
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }
}
