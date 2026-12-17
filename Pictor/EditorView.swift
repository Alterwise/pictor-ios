import PictorCore
import PictorRender
import SwiftUI

/// 标注编辑器：和 Mac 版截图工具条同一套 14 种工具。
struct EditorView: View {
    @StateObject private var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var shareURL: URL?
    @State private var recognizeImage: IdentifiedImage?
    @State private var beautifyImage: IdentifiedImage?

    init(target: EditTarget) {
        _model = StateObject(wrappedValue: EditorModel(target: target))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CanvasView(controller: model.controller, revision: model.revision)
                    .background(Color(.secondarySystemBackground))
                    .overlay(alignment: .top) { toastView }
                    .overlay { if model.busy { ProgressView().controlSize(.large) } }
                styleBar
                toolStrip
                actionBar
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .alert(t("文字", "Text"), isPresented: Binding(get: { model.editingText != nil },
                                                    set: { if !$0 { model.cancelText() } })) {
            TextField(t("输入文字", "Type text"), text: $model.textDraft)
            Button(t("取消", "Cancel"), role: .cancel) { model.cancelText() }
            Button(t("好", "OK")) { model.commitText() }
        }
        .sheet(item: Binding(get: { shareURL.map(IdentifiedURL.init) }, set: { shareURL = $0?.url })) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(item: $recognizeImage) { item in RecognizeView(image: item.image) }
        .sheet(item: $beautifyImage) { item in BeautifyView(image: item.image, scale: model.controller.model.scale) }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .accessibilityLabel(t("关闭", "Close"))
                .keyboardShortcut(.escape, modifiers: [])
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.controller.document.canUndo)
                .keyboardShortcut("z", modifiers: .command)
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.controller.document.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            Button { if let image = model.export() { shareURL = Output.temporaryFile(image) } } label: {
                Image(systemName: "square.and.arrow.up")
            }
            Button { Task { await model.finish() } } label: { Text(t("完成", "Done")).bold() }
                .keyboardShortcut(.return, modifiers: [])
        }
    }

    @ViewBuilder private var toastView: some View {
        if let toast = model.toast {
            Text(toast).font(.callout).padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule()).padding(.top, 8)
                .transition(.opacity)
        }
    }

    /// 颜色、粗细；马赛克和模糊选「拖框 / 涂抹」，测量选「直线 / 矩形」。
    @ViewBuilder private var styleBar: some View {
        let tool = model.controller.styleTool
        HStack(spacing: 10) {
            if tool == .mosaic || tool == .blur {
                Picker("", selection: Binding(get: { model.controller.brushMode },
                                              set: { model.controller.brushMode = $0 })) {
                    Text(t("拖框", "Box")).tag(false)
                    Text(t("涂抹", "Brush")).tag(true)
                }.pickerStyle(.segmented).frame(width: 130)
            } else if tool == .crop {
                Text(t("拖框裁剪，或按比例：", "Drag to crop, or:")).font(.caption).foregroundStyle(.secondary)
                ForEach([("1:1", 1.0), ("4:3", 4.0 / 3), ("16:9", 16.0 / 9), ("9:16", 9.0 / 16)], id: \.0) { item in
                    Button(item.0) { model.crop(ratio: item.1) }.buttonStyle(.bordered).controlSize(.small)
                }
            } else if tool == .measure {
                Picker("", selection: Binding(get: { model.controller.measureRectMode },
                                              set: { model.controller.measureRectMode = $0 })) {
                    Text(t("直线", "Line")).tag(false)
                    Text(t("矩形", "Box")).tag(true)
                }.pickerStyle(.segmented).frame(width: 130)
            }
            if tool?.usesColor ?? true {
                ForEach(Array(RGBA.presets.enumerated()), id: \.offset) { _, color in
                    let selected = model.style.color == color
                    Circle().fill(Color(red: color.r, green: color.g, blue: color.b))
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary, lineWidth: selected ? 2.5 : 0).padding(-3))
                        .onTapGesture { var s = model.style; s.color = color; model.style = s }
                }
            }
            if let tool, [.text, .counter].contains(tool) {
                Slider(value: Binding(get: { model.style.fontSize }, set: { var s = model.style; s.fontSize = $0; model.style = s }),
                       in: 10...48)
            } else if tool.map({ ![.spotlight, .crop, .magnifier].contains($0) }) ?? false {
                Slider(value: Binding(get: { model.style.lineWidth }, set: { var s = model.style; s.lineWidth = $0; model.style = s }),
                       in: tool == .mosaic || tool == .blur || tool == .highlighter ? 6...48 : 1...12)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 14).frame(height: 44)
    }

    private var toolStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                toolButton(nil, symbol: "hand.point.up.left", title: t("选择", "Select"))
                ForEach(AnnotationTool.allCases, id: \.self) { tool in
                    toolButton(tool, symbol: tool.symbol, title: tool.title)
                }
            }.padding(.horizontal, 10)
        }
        .frame(height: 58)
    }

    private func toolButton(_ tool: AnnotationTool?, symbol: String, title: String) -> some View {
        let selected = model.tool == tool
        return Button { model.tool = tool } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18))
                Text(title).font(.system(size: 10))
            }
            .frame(width: 54, height: 50)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        // iPad 外接键盘：和 Mac 截图工具条一样按字母切工具（R 方框、A 箭头、M 马赛克……），V 切回「选择」。
        .keyboardShortcut(KeyEquivalent(tool?.letter ?? "v"), modifiers: [])
    }

    private var actionBar: some View {
        HStack {
            actionButton("text.viewfinder", t("识别文字", "Text")) {
                if let image = model.export() { recognizeImage = IdentifiedImage(image: image) }
            }
            actionButton("eye.slash", t("自动打码", "Redact")) { Task { await model.autoRedact() } }
            actionButton("sparkles", t("美化", "Beautify")) {
                if let image = model.export() { beautifyImage = IdentifiedImage(image: image) }
            }
            if model.controller.selectedID != nil {
                actionButton("trash", t("删除", "Delete")) { model.deleteSelected() }
                    .keyboardShortcut(.delete, modifiers: [])
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    private func actionButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
    }
}

struct IdentifiedImage: Identifiable {
    let id = UUID()
    let image: CGImage
}

struct IdentifiedURL: Identifiable {
    let url: URL
    var id: URL { url }
}
