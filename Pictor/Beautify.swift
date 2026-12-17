import PictorCore
import PictorRender
import SwiftUI

/// 美化的背景：6 种预设（3 种渐变、3 种纯色）。
enum BeautifyBackground: Int, CaseIterable, Identifiable {
    case indigo, sunset, ocean, mist, white, graphite
    var id: Int { rawValue }

    var colors: [CGColor] {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        switch self {
        case .indigo: return [c(0.36, 0.33, 0.85), c(0.62, 0.33, 0.80)]
        case .sunset: return [c(1.0, 0.62, 0.38), c(0.96, 0.36, 0.54)]
        case .ocean: return [c(0.18, 0.74, 0.76), c(0.20, 0.42, 0.86)]
        case .mist: return [c(0.93, 0.94, 0.96)]
        case .white: return [c(1, 1, 1)]
        case .graphite: return [c(0.17, 0.18, 0.21)]
        }
    }
}

/// 美化和带壳的参数，单位是点（出图时乘每点像素数）。
struct BeautifyOptions: Equatable {
    var background: BeautifyBackground = .indigo
    var padding: CGFloat = 48
    var cornerRadius: CGFloat = 12
    var shadow = true
    var ratio: AspectRatio = .auto
    var frame: DeviceFrame?
}

/// 出美化图：背景 + 留白 + 圆角 + 阴影 + 比例，可选套壳。排版用 PictorCore 的 BeautifyLayout、DeviceFrameLayout（和 Mac 同一套）。
enum BeautifyRenderer {
    static func render(_ image: CGImage, scale: CGFloat, options o: BeautifyOptions) -> CGImage? {
        let content = CGSize(width: image.width, height: image.height)
        let frame = o.frame.map { DeviceFrameLayout.make($0, content: content, scale: scale) }
        let layout = BeautifyLayout.make(content: frame?.size ?? content, padding: o.padding * scale, ratio: o.ratio)
        let width = Int(layout.canvas.width), height = Int(layout.canvas.height)
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        let canvas = CGRect(origin: .zero, size: layout.canvas)
        let colors = o.background.colors
        if colors.count > 1, let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: canvas.maxX, y: canvas.maxY), options: [])
        } else {
            ctx.setFillColor(colors[0])
            ctx.fill(canvas)
        }
        let box = layout.image
        if let frame, let kind = o.frame {
            drawFrame(kind, frame, at: box.origin, image: image, scale: scale, shadow: o.shadow, ctx: ctx)
        } else {
            let path = CGPath(roundedRect: box, cornerWidth: o.cornerRadius * scale, cornerHeight: o.cornerRadius * scale,
                              transform: nil)
            if o.shadow { shadowed(path, scale: scale, ctx: ctx) }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            AnnotationRenderer.drawImage(image, in: box, ctx: ctx)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    private static func shadowed(_ path: CGPath, scale: CGFloat, ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 10 * scale), blur: 28 * scale,
                      color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// 四种自己画的通用外壳：线条和色块，不像任何具体品牌型号。
    private static func drawFrame(_ kind: DeviceFrame, _ f: DeviceFrameLayout, at origin: CGPoint, image: CGImage,
                                  scale: CGFloat, shadow: Bool, ctx: CGContext) {
        func gray(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v, green: v, blue: v, alpha: a) }
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        let whole = CGRect(origin: .zero, size: f.size)
        let screen = f.screen
        switch kind {
        case .macWindow, .browser:
            let path = CGPath(roundedRect: whole, cornerWidth: f.cornerRadius, cornerHeight: f.cornerRadius, transform: nil)
            if shadow { shadowed(path, scale: scale, ctx: ctx) }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.setFillColor(gray(0.94))
            ctx.fill(whole)
            AnnotationRenderer.drawImage(image, in: screen, ctx: ctx)
            ctx.restoreGState()
            let dotY = kind == .macWindow ? f.barHeight / 2 : 14 * scale
            let r = 6 * scale
            for (i, color) in [CGColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1),
                               CGColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                               CGColor(srgbRed: 0.16, green: 0.79, blue: 0.25, alpha: 1)].enumerated() {
                ctx.setFillColor(color)
                ctx.fillEllipse(in: CGRect(x: 14 * scale + CGFloat(i) * 20 * scale - r, y: dotY - r, width: r * 2, height: r * 2))
            }
            if kind == .browser {
                let bar = CGRect(x: 14 * scale, y: 30 * scale, width: f.size.width - 28 * scale, height: 24 * scale)
                ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 12 * scale, cornerHeight: 12 * scale, transform: nil))
                ctx.setFillColor(gray(1))
                ctx.fillPath()
            }
        case .laptop:
            let bezel = screen.minY / 1.5
            let lid = CGRect(x: screen.minX - bezel, y: 0, width: screen.width + bezel * 2, height: screen.maxY + bezel)
            let lidPath = CGPath(roundedRect: lid, cornerWidth: f.cornerRadius, cornerHeight: f.cornerRadius, transform: nil)
            if shadow { shadowed(lidPath, scale: scale, ctx: ctx) }
            ctx.addPath(lidPath)
            ctx.setFillColor(gray(0.12))
            ctx.fillPath()
            AnnotationRenderer.drawImage(image, in: screen, ctx: ctx)
            let base = CGRect(x: 0, y: lid.maxY, width: f.size.width, height: f.barHeight)
            ctx.addPath(CGPath(roundedRect: base, cornerWidth: f.barHeight / 2, cornerHeight: f.barHeight / 2, transform: nil))
            ctx.setFillColor(gray(0.78))
            ctx.fillPath()
            ctx.setFillColor(gray(0.62))
            ctx.fill(CGRect(x: f.size.width / 2 - f.size.width * 0.08, y: lid.maxY, width: f.size.width * 0.16, height: f.barHeight * 0.35))
        case .phone:
            let path = CGPath(roundedRect: whole, cornerWidth: f.cornerRadius, cornerHeight: f.cornerRadius, transform: nil)
            if shadow { shadowed(path, scale: scale, ctx: ctx) }
            ctx.addPath(path)
            ctx.setFillColor(gray(0.1))
            ctx.fillPath()
            let inner = max(0, f.cornerRadius - screen.minX)
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: screen, cornerWidth: inner, cornerHeight: inner, transform: nil))
            ctx.clip()
            AnnotationRenderer.drawImage(image, in: screen, ctx: ctx)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }
}

/// 美化面板：上面实时预览，下面调参数；参数下次还记得。
struct BeautifyView: View {
    let image: CGImage
    let scale: CGFloat
    @Environment(\.dismiss) private var dismiss
    @AppStorage("beautify.background") private var background = BeautifyBackground.indigo.rawValue
    @AppStorage("beautify.padding") private var padding = 48.0
    @AppStorage("beautify.corner") private var corner = 12.0
    @AppStorage("beautify.shadow") private var shadow = true
    @AppStorage("beautify.ratio") private var ratio = AspectRatio.auto.rawValue
    @AppStorage("beautify.frame") private var frame = ""
    @State private var output: CGImage?
    @State private var shareURL: URL?
    @State private var toast: String?
    @State private var historyName: String?

    private var options: BeautifyOptions {
        BeautifyOptions(background: BeautifyBackground(rawValue: background) ?? .indigo, padding: padding,
                        cornerRadius: corner, shadow: shadow, ratio: AspectRatio(rawValue: ratio) ?? .auto,
                        frame: DeviceFrame(rawValue: frame))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Color(.secondarySystemBackground)
                    if let output { Image(decorative: output, scale: 1).resizable().scaledToFit().padding(12) }
                    if let toast {
                        Text(toast).padding(10).background(.regularMaterial, in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
                    }
                }
                Form {
                    Picker(t("外壳", "Frame"), selection: $frame) {
                        Text(t("不套壳", "None")).tag("")
                        Text(t("Mac 窗口", "Mac window")).tag(DeviceFrame.macWindow.rawValue)
                        Text(t("浏览器", "Browser")).tag(DeviceFrame.browser.rawValue)
                        Text(t("笔记本", "Laptop")).tag(DeviceFrame.laptop.rawValue)
                        Text(t("手机", "Phone")).tag(DeviceFrame.phone.rawValue)
                    }
                    HStack {
                        Text(t("背景", "Background"))
                        Spacer()
                        ForEach(BeautifyBackground.allCases) { bg in
                            Circle().fill(swatch(bg)).frame(width: 26, height: 26)
                                .overlay(Circle().stroke(Color.primary.opacity(0.2)))
                                .overlay(Circle().stroke(Color.accentColor, lineWidth: background == bg.rawValue ? 3 : 0).padding(-3))
                                .onTapGesture { background = bg.rawValue }
                        }
                    }
                    LabeledContent(t("留白", "Padding")) {
                        Slider(value: $padding, in: 0...200); Text("\(Int(padding))").monospacedDigit().frame(width: 34)
                    }
                    if frame.isEmpty {
                        LabeledContent(t("圆角", "Corners")) {
                            Slider(value: $corner, in: 0...40); Text("\(Int(corner))").monospacedDigit().frame(width: 34)
                        }
                    }
                    Toggle(t("阴影", "Shadow"), isOn: $shadow)
                    Picker(t("比例", "Ratio"), selection: $ratio) {
                        Text(t("自动", "Auto")).tag(AspectRatio.auto.rawValue)
                        Text("16:9").tag(AspectRatio.wide.rawValue)
                        Text("4:3").tag(AspectRatio.standard.rawValue)
                        Text("1:1").tag(AspectRatio.square.rawValue)
                    }.pickerStyle(.segmented)
                }
                .frame(maxHeight: 340)
            }
            .navigationTitle(t("美化", "Beautify"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("关闭", "Close")) { dismiss() } }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button { shareURL = deliver().flatMap { Output.temporaryFile($0.data) } } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    Button(t("存相册", "Save")) { save() }.bold()
                }
            }
            .sheet(item: Binding(get: { shareURL.map(IdentifiedURL.init) }, set: { shareURL = $0?.url })) {
                ShareSheet(items: [$0.url])
            }
        }
        .task(id: options) { output = BeautifyRenderer.render(image, scale: scale, options: options) }
    }

    private func swatch(_ bg: BeautifyBackground) -> some ShapeStyle {
        let colors = bg.colors.map { Color(cgColor: $0) }
        return LinearGradient(colors: colors.count > 1 ? colors : [colors[0], colors[0]],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 编码并记进历史；同一次美化反复存只留最后一份。
    private func deliver() -> (image: CGImage, data: Data)? {
        guard let output, let data = Output.encode(output) else { return nil }
        historyName = HistoryStore.shared.record(output, data: data, replacing: historyName) ?? historyName
        return (output, data)
    }

    private func save() {
        guard let (image, data) = deliver() else { return }
        Output.copy(image)
        Task {
            let saved = await Output.saveToPhotos(data)
            toast = saved ? t("已存入相册，并已复制", "Saved to Photos and copied") : t("已复制（没存相册）", "Copied (not saved)")
        }
    }
}
