import ImageIO
import PictorCore
import SwiftUI
import Photos
import UIKit
import UniformTypeIdentifiers

/// 出图：编码成 PNG / JPG / HEIC、存相册、复制、分享。
enum Output {
    static func encode(_ image: CGImage, format: ExportFormat = .current) -> Data? {
        let type: UTType = format == .png ? .png : (format == .jpg ? .jpeg : .heic)
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        let options: [CFString: Any] = format == .png ? [:] : [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func copy(_ image: CGImage) {
        UIPasteboard.general.image = UIImage(cgImage: image)
    }

    /// 存进相册（只要「添加照片」权限）。
    static func saveToPhotos(_ data: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            return true
        } catch { return false }
    }

    /// 文件名照 Mac 版：「Pictor 2026-12-16 21.30.12.png」。
    static func fileName(ext: String) -> String {
        FileNamer.name(for: Date(), extension: ext, existing: [])
    }

    /// 分享用的临时文件。
    static func temporaryFile(_ data: Data) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(ext: ExportFormat.current.rawValue))
        return (try? data.write(to: url)) != nil ? url : nil
    }

    /// 视频存进相册。
    static func saveVideoToPhotos(_ url: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
            }
            return true
        } catch { return false }
    }

    /// UIImage 转成方向已摆正的 CGImage（相册里的图可能带旋转信息）。
    static func upright(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }.cgImage
    }
}

/// 系统分享面板。
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
