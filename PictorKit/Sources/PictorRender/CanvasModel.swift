import CoreGraphics
import CoreText
import Foundation
import CoreImage
import PictorCore

/// 一张正在标注的图：底图（像素）、每点几像素、标注文档，以及马赛克、模糊用的处理过的底图（第一次用时才算）。
@MainActor
public final class CanvasModel {
    public let baseImage: CGImage
    public let scale: CGFloat
    public var document: AnnotationDocument
    private var pixelatedCache: CGImage?
    private var blurredCache: CGImage?
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    public init(baseImage: CGImage, scale: CGFloat, document: AnnotationDocument? = nil) {
        self.baseImage = baseImage
        self.scale = scale
        self.document = document ?? AnnotationDocument(canvasSize: CGSize(width: CGFloat(baseImage.width) / scale,
                                                                          height: CGFloat(baseImage.height) / scale))
    }

    /// 底图里当前画布（裁剪后）那一块的像素范围。
    public var cropPixelRect: CGRect {
        let origin = document.cropOrigin, size = document.canvasSize
        return SelectionGeometry.pixelRect(CGRect(origin: origin, size: size), scale: scale)
            .intersection(CGRect(x: 0, y: 0, width: baseImage.width, height: baseImage.height))
    }

    public var pixelated: CGImage {
        if let pixelatedCache { return pixelatedCache }
        let block = max(8, 9 * scale)
        let input = CIImage(cgImage: baseImage)
        let filter = CIFilter(name: "CIPixellate", parameters: [
            kCIInputImageKey: input.clampedToExtent(), kCIInputScaleKey: block,
            kCIInputCenterKey: CIVector(x: 0, y: 0),
        ])
        let output = filter?.outputImage?.cropped(to: input.extent)
        let image = output.flatMap { Self.ciContext.createCGImage($0, from: input.extent) } ?? baseImage
        pixelatedCache = image
        return image
    }

    public var blurred: CGImage {
        if let blurredCache { return blurredCache }
        let input = CIImage(cgImage: baseImage)
        let output = input.clampedToExtent()
            .applyingGaussianBlur(sigma: Double(7 * scale))
            .cropped(to: input.extent)
        let image = Self.ciContext.createCGImage(output, from: input.extent) ?? baseImage
        blurredCache = image
        return image
    }
}
