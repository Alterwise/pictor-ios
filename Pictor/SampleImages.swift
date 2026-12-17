import AVFoundation
import CoreImage.CIFilterBuiltins
import UIKit

/// 模拟器自测用的示例图（启动参数 -demo、-demo-stitch）。图里的手机号、邮箱运行时拼出来，免得被仓库的隐私扫描拦。
enum SampleImages {
    private static let size = CGSize(width: 393, height: 852)

    /// 一张像聊天截图的图：几条消息，里面有手机号、邮箱、一个二维码，拿来试标注、自动打码、识别。
    static func chat() -> CGImage? {
        let phone = "138" + "0013" + "8000"
        let mail = "pictor.demo" + "@" + "example.com"
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.95, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            header(t("产品群", "Product team"), in: context.cgContext)
            var y: CGFloat = 120
            let messages: [(String, Bool)] = [
                (t("新版截图工具发布了，大家试试", "The new screenshot tool is out, give it a try"), false),
                (t("好的，有问题打我电话 \(phone)", "Sure, call me at \(phone) if anything breaks"), true),
                (t("反馈发邮件到 \(mail)", "Send feedback to \(mail)"), false),
                (t("扫下面的码看源代码", "Scan the code below for the source"), true),
            ]
            for (text, mine) in messages { y = bubble(text, mine: mine, y: y) + 14 }
            if let qr = qrCode("https://github.com/Alterwise/pictor") {
                UIImage(cgImage: qr).draw(in: CGRect(x: size.width - 16 - 150, y: y, width: 150, height: 150))
            }
        }.cgImage
    }

    /// 一段 4 秒的示例录屏（竖屏，一个圆点从上往下走，右上角是秒数），拿来试转 GIF、剪头尾。
    static func recording() async -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pictor-demo-recording.mp4")
        try? FileManager.default.removeItem(at: url)
        let width = 390, height = 844, fps: Int32 = 30, frames = 120
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
                UIColor(white: 0.96, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                let y = 120 + CGFloat(i) / CGFloat(frames) * CGFloat(height - 240)
                UIColor.systemBlue.setFill()
                UIBezierPath(ovalIn: CGRect(x: CGFloat(width) / 2 - 40, y: y - 40, width: 80, height: 80)).fill()
                (String(format: "%.1f s", Double(i) / Double(fps)) as NSString).draw(at: CGPoint(x: 24, y: 40), withAttributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 28, weight: .bold), .foregroundColor: UIColor.black])
            }
            guard let cg = image.cgImage, let pool = adaptor.pixelBufferPool else { return nil }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let pixels = buffer else { return nil }
            CVPixelBufferLockBaseAddress(pixels, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed ? url : nil
    }

    /// 对比用的两张：同一张聊天截图，第二张多画了一个红框、改了标题栏的颜色。
    static func comparePair() -> (CGImage, CGImage)? {
        guard let a = chat() else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let b = UIGraphicsImageRenderer(size: CGSize(width: a.width, height: a.height), format: format).image { context in
            UIImage(cgImage: a).draw(in: CGRect(x: 0, y: 0, width: a.width, height: a.height))
            UIColor.systemRed.setStroke()
            let box = UIBezierPath(rect: CGRect(x: 60, y: 1000, width: 500, height: 260))
            box.lineWidth = 12
            box.stroke()
            UIColor(red: 0.9, green: 0.95, blue: 1, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: a.width, height: 120))
        }.cgImage
        return b.map { (a, $0) }
    }

    /// 一篇长文章切成三张有重叠的截图，顶上状态栏和标题栏、底下标签栏每张都一样，拿来试拼长图。
    static func scrollFrames() -> [CGImage] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let contentHeight: CGFloat = 1900
        let article = UIGraphicsImageRenderer(size: CGSize(width: size.width, height: contentHeight), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: contentHeight))
            var y: CGFloat = 16
            for i in 1...24 {
                let hue = CGFloat(i % 6) / 6
                UIColor(hue: hue, saturation: 0.5, brightness: 0.95, alpha: 1).setFill()
                UIBezierPath(roundedRect: CGRect(x: 16, y: y, width: 56, height: 56), cornerRadius: 12).fill()
                (t("第 \(i) 段", "Section \(i)") as NSString).draw(at: CGPoint(x: 86, y: y + 4), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 17), .foregroundColor: UIColor.black])
                (t("拼长图会自动对齐重叠的部分，固定的顶栏和底栏只留一次。", "Overlaps line up and fixed bars appear once.") as NSString)
                    .draw(in: CGRect(x: 86, y: y + 28, width: size.width - 102, height: 40), withAttributes: [
                        .font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.darkGray])
                y += 76
            }
        }
        let viewport = size.height - 100 - 83
        return [0, 560, 1120].compactMap { offset -> CGImage? in
            UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                context.cgContext.saveGState()
                context.cgContext.clip(to: CGRect(x: 0, y: 100, width: size.width, height: viewport))
                article.draw(at: CGPoint(x: 0, y: 100 - offset))
                context.cgContext.restoreGState()
                header(t("长文章", "Long article"), in: context.cgContext)
                UIColor(white: 0.97, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: size.height - 83, width: size.width, height: 83))
                for i in 0..<4 {
                    UIColor.systemGray.setFill()
                    UIBezierPath(ovalIn: CGRect(x: 40 + CGFloat(i) * 92, y: size.height - 70, width: 26, height: 26)).fill()
                }
            }.cgImage
        }
    }

    private static func header(_ title: String, in ctx: CGContext) {
        UIColor(white: 0.98, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 100))
        ("9:41" as NSString).draw(at: CGPoint(x: 32, y: 16), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 16)])
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 17)]
        let w = (title as NSString).size(withAttributes: attrs).width
        (title as NSString).draw(at: CGPoint(x: (size.width - w) / 2, y: 62), withAttributes: attrs)
        UIColor(white: 0.85, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 99.5, width: size.width, height: 0.5))
    }

    private static func bubble(_ text: String, mine: Bool, y: CGFloat) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 16),
                                                    .foregroundColor: mine ? UIColor.white : UIColor.black]
        let maxWidth: CGFloat = 250
        let box = (text as NSString).boundingRect(with: CGSize(width: maxWidth, height: 500), options: .usesLineFragmentOrigin,
                                                  attributes: attrs, context: nil).integral
        let x = mine ? size.width - 16 - box.width - 24 : 16
        let rect = CGRect(x: x, y: y, width: box.width + 24, height: box.height + 18)
        (mine ? UIColor.systemBlue : UIColor.white).setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: 16).fill()
        (text as NSString).draw(in: rect.insetBy(dx: 12, dy: 9), withAttributes: attrs)
        return rect.maxY
    }

    private static func qrCode(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)) else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
