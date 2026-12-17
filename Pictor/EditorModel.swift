import PictorCore
import PictorRender
import SwiftUI

/// 一张要编辑的图。
/// 打开时按设置处理截图边角（和 Mac 版 v0.1.5 同一套 CornerStyle）：iOS 的图都按区域截图算，选「圆角」就切成 12 点圆角。
struct EditTarget: Identifiable {
    let id = UUID()
    let image: CGImage

    init(image: CGImage) {
        let scale = Self.scale(for: image)
        if CornerStyle.current.action(for: .area) == .round,
           let rounded = CornerShaping.rounded(image, radius: CornerShaping.roundedRadius(scale: scale)) {
            self.image = rounded
        } else {
            self.image = image
        }
    }

    /// 每点几像素：让画布宽度大约 420 点，线宽、字号在手机上看起来和 Mac 上截图时一样。
    static func scale(for image: CGImage) -> CGFloat { max(1, (CGFloat(image.width) / 420).rounded()) }
    var scale: CGFloat { Self.scale(for: image) }
}

extension CornerStyle {
    static var current: CornerStyle {
        get { CornerStyle(stored: UserDefaults.standard.string(forKey: "cornerStyle")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "cornerStyle") }
    }
}

/// 编辑器状态：包一层共用的 CanvasController，把它的变化转成 SwiftUI 刷新。
@MainActor
final class EditorModel: ObservableObject {
    let controller: CanvasController
    @Published private(set) var revision = 0
    @Published var editingText: (id: UUID?, origin: CGPoint, style: AnnotationStyle)?
    @Published var textDraft = ""
    @Published var toast: String?
    @Published var busy = false
    /// 取色模式（按住出放大镜，松手复制颜色）；不在取色时是 nil。
    @Published private(set) var eyedropper: Eyedropper?
    @Published private(set) var pickedColor: RGB8?
    /// 这次编辑在历史里留的那一份；再点「完成」就换掉它，不留两张。
    private var historyName: String?
    /// 上次完成、分享之后又改过没有：关编辑器时要不要提醒。
    private var savedChange: Int?
    /// 正开着的编辑器。别处要换成另一张图时（分享进来、点小组件），先把没保存的标注存进历史。
    static weak var active: EditorModel?

    init(target: EditTarget) {
        controller = CanvasController(model: CanvasModel(baseImage: target.image, scale: target.scale),
                                      settings: StyleStore.shared)
        controller.tool = .arrow
        Self.active = self
        let refresh: () -> Void = { [weak self] in self?.revision += 1 }
        controller.onChange = refresh
        controller.onSelectionChanged = refresh
        controller.onCanvasResized = refresh
        controller.onEditText = { [weak self] id, origin, string, style in
            guard let self else { return }
            self.controller.hiddenWhileEditing = id
            self.textDraft = string
            self.editingText = (id, origin, style)
        }
    }

    var tool: AnnotationTool? {
        get { controller.tool }
        set { eyedropper = nil; controller.tool = newValue; revision += 1 }
    }

    /// 打开、关上取色。颜色从这一刻的画面里取。
    func toggleEyedropper() {
        if eyedropper != nil {
            eyedropper = nil
        } else if let image = export() {
            controller.deselect()
            eyedropper = Eyedropper(image: image, scale: controller.model.scale)
            show(t("按住图上任意一点，松手复制颜色", "Touch and hold anywhere, lift to copy the color"))
        }
        revision += 1
    }

    /// 取到一个颜色：按设置的格式复制，留在取色模式里可以接着取。
    func picked(_ color: RGB8) {
        pickedColor = color
        let text = ColorFormat.current.string(color)
        UIPasteboard.general.string = text
        show(t("已复制 \(text)", "Copied \(text)"))
    }

    var style: AnnotationStyle {
        get { controller.currentStyle }
        set { controller.applyStyle(newValue); revision += 1 }
    }

    /// 拖粗细、字号滑块时用：一路合并成一步撤销。
    func dragStyle(_ style: AnnotationStyle) { controller.applyStyle(style, merging: true); revision += 1 }
    func endStyleDrag() { controller.endStyleRun() }

    func commitText() {
        guard let editing = editingText else { return }
        let text = textDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty || editing.id != nil {
            controller.commitText(id: editing.id, origin: editing.origin, string: text, style: editing.style)
        }
        cancelText()
    }

    func cancelText() {
        controller.hiddenWhileEditing = nil
        editingText = nil
        revision += 1
    }

    /// 裁剪预设比例（宽:高）：在当前画布里取最大的这个比例的框，居中裁，可撤销。
    func crop(ratio: CGFloat) {
        let size = controller.document.canvasSize
        guard size.width > 0, size.height > 0, ratio > 0 else { return }
        var w = size.width, h = size.width / ratio
        if h > size.height { h = size.height; w = h * ratio }
        let rect = CGRect(x: ((size.width - w) / 2).rounded(), y: ((size.height - h) / 2).rounded(),
                          width: w.rounded(), height: h.rounded())
        guard rect.width >= 8, rect.height >= 8, rect.size != size else { return }
        controller.model.document.crop(to: rect)
        revision += 1
    }

    func undo() { controller.undo(); revision += 1 }
    func redo() { controller.redo(); revision += 1 }
    func deleteSelected() { controller.deleteSelected(); revision += 1 }

    /// 导出最终的图（测量标记不画进去，和 Mac 默认一样）。
    func export() -> CGImage? { CanvasExporter.image(of: controller.model, includeMeasure: false) }

    func show(_ message: String) {
        toast = message
        Task { try? await Task.sleep(for: .seconds(2)); if toast == message { toast = nil } }
    }

    /// 有标注还没完成、没分享过。
    var hasUnsavedEdits: Bool { controller.document.hasEdits && savedChange != controller.document.changeCount }

    /// 导出并记进历史，返回编码好的数据。
    private func deliver() -> (image: CGImage, data: Data)? {
        guard let image = export(), let data = Output.encode(image) else { return nil }
        historyName = HistoryStore.shared.record(image, data: data, replacing: historyName) ?? historyName
        savedChange = controller.document.changeCount
        return (image, data)
    }

    /// 编辑器要被别的图顶掉了：没保存的标注先存进历史，关了历史也存，免得白画。返回存了没有。
    func stash() -> Bool {
        guard hasUnsavedEdits, let image = export(), let data = Output.encode(image) else { return false }
        savedChange = controller.document.changeCount
        return HistoryStore.shared.record(image, data: data, replacing: historyName, force: true) != nil
    }

    /// 分享用的临时文件。
    func shareFile() -> URL? { deliver().flatMap { Output.temporaryFile($0.data) } }

    /// 完成：存相册 + 复制。
    func finish() async {
        guard let (image, data) = deliver() else { return }
        Output.copy(image)
        let saved = await Output.saveToPhotos(data)
        show(saved ? t("已存入相册，并已复制", "Saved to Photos and copied")
                   : t("已复制（没有相册权限，没存）", "Copied (no Photos access, not saved)"))
    }

    /// 自动打码：识别文字，按六类规则找敏感信息，每处盖一个马赛克（可撤销、可单独删）。
    func autoRedact() async {
        busy = true
        defer { busy = false }
        let model = controller.model
        let lines = await TextRecognizer.recognize(model.baseImage)
        let size = CGSize(width: model.baseImage.width, height: model.baseImage.height)
        let origin = model.document.cropOrigin
        var shapes: [AnnotationShape] = []
        for line in lines {
            for match in SensitiveDetector.matches(in: line.text) {
                guard let box = TextRecognizer.box(of: match.range, in: line, imageSize: size) else { continue }
                let rect = CGRect(x: box.minX / model.scale - origin.x - 2, y: box.minY / model.scale - origin.y - 2,
                                  width: box.width / model.scale + 4, height: box.height / model.scale + 4)
                shapes.append(.mosaic(rect))
            }
        }
        if shapes.isEmpty {
            show(t("没找到敏感信息", "No sensitive text found"))
        } else {
            _ = model.document.add(contentsOf: shapes, style: AnnotationTool.mosaic.defaultStyle)
            revision += 1
            show(t("打了 \(shapes.count) 处码，不对的可以单独删或撤销", "Redacted \(shapes.count) spots; undo or delete any"))
        }
    }
}
