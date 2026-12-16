import PictorCore
import PictorRender
import SwiftUI

/// 一张要编辑的图。
struct EditTarget: Identifiable {
    let id = UUID()
    let image: CGImage

    /// 每点几像素：让画布宽度大约 420 点，线宽、字号在手机上看起来和 Mac 上截图时一样。
    var scale: CGFloat { max(1, (CGFloat(image.width) / 420).rounded()) }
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

    init(target: EditTarget) {
        controller = CanvasController(model: CanvasModel(baseImage: target.image, scale: target.scale),
                                      settings: StyleStore.shared)
        controller.tool = .arrow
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
        set { controller.tool = newValue; revision += 1 }
    }

    var style: AnnotationStyle {
        get { controller.currentStyle }
        set { controller.applyStyle(newValue); revision += 1 }
    }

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

    func undo() { controller.undo(); revision += 1 }
    func redo() { controller.redo(); revision += 1 }
    func deleteSelected() { controller.deleteSelected(); revision += 1 }

    /// 导出最终的图（测量标记不画进去，和 Mac 默认一样）。
    func export() -> CGImage? { CanvasExporter.image(of: controller.model, includeMeasure: false) }

    func show(_ message: String) {
        toast = message
        Task { try? await Task.sleep(for: .seconds(2)); if toast == message { toast = nil } }
    }

    /// 完成：存相册 + 复制。
    func finish() async {
        guard let image = export() else { return }
        Output.copy(image)
        let saved = await Output.saveToPhotos(image)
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
