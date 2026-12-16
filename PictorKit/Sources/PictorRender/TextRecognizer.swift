import CoreGraphics
import Foundation
import PictorCore
import Vision

/// 用系统的 Vision 识别图里的文字和二维码。
public enum TextRecognizer {
    /// 识别出的一行文字，带 Vision 原始结果（自动打码要用它算一段文字的位置）。
    public struct Line {
        public let text: String
        /// 左上原点、图片像素。
        public let box: CGRect
        public let candidate: VNRecognizedText
    }

    public static let languages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]

    /// 识别文字，返回每一行（左上原点、像素坐标）。
    public static func recognize(_ image: CGImage) async -> [Line] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = languages
                request.automaticallyDetectsLanguage = true
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                try? handler.perform([request])
                let width = CGFloat(image.width), height = CGFloat(image.height)
                let lines: [Line] = (request.results ?? []).compactMap { observation in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    return Line(text: candidate.string, box: pixelRect(observation.boundingBox, width: width, height: height),
                                candidate: candidate)
                }
                continuation.resume(returning: lines)
            }
        }
    }

    /// 识别结果拼成文字（按位置分行）。
    public static func text(of lines: [Line]) -> String {
        TextLayout.join(lines.map { TextFragment(text: $0.text, box: $0.box) })
    }

    /// 某一行里一段文字的位置（左上原点、像素）。
    public static func box(of range: NSRange, in line: Line, imageSize: CGSize) -> CGRect? {
        guard let swiftRange = Range(range, in: line.text),
              let observation = try? line.candidate.boundingBox(for: swiftRange) else { return nil }
        return pixelRect(observation.boundingBox, width: imageSize.width, height: imageSize.height)
    }

    /// 识别图里的二维码、条形码，返回内容。
    public static func barcodes(in image: CGImage) async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let request = VNDetectBarcodesRequest()
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                try? handler.perform([request])
                var seen = Set<String>()
                let values = (request.results ?? []).compactMap(\.payloadStringValue).filter { seen.insert($0).inserted }
                continuation.resume(returning: values)
            }
        }
    }

    /// Vision 的归一化坐标（左下原点）换成左上原点的像素矩形。
    private static func pixelRect(_ normalized: CGRect, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: normalized.minX * width, y: (1 - normalized.maxY) * height,
               width: normalized.width * width, height: normalized.height * height)
    }
}
