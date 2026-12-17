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
    @State private var confirmClose = false

    init(target: EditTarget) {
        _model = StateObject(wrappedValue: EditorModel(target: target))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CanvasView(controller: model.controller, revision: model.revision, eyedropper: model.eyedropper,
                           onPick: { model.picked($0) })
                    .background(Color(.secondarySystemBackground))
                    .overlay(alignment: .top) { toastView }
                    .overlay { if model.busy { ProgressView().controlSize(.large) } }
                styleBar
                toolStrip
                actionBar
            }
            // 输入文字时键盘盖在工具条上就行，别把画布挤小。
            .ignoresSafeArea(.keyboard)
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
        .confirmationDialog(t("标注还没保存", "Your annotations aren't saved"), isPresented: $confirmClose, titleVisibility: .visible) {
            Button(t("完成并关闭", "Save and close")) { Task { await model.finish(); dismiss() } }
            Button(t("丢掉标注", "Discard"), role: .destructive) { dismiss() }
            Button(t("接着改", "Keep editing"), role: .cancel) {}
        }
        .sheet(item: $recognizeImage) { item in RecognizeView(image: item.image) }
        .sheet(item: $beautifyImage) { item in BeautifyView(image: item.image, scale: model.controller.model.scale) }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { if model.hasUnsavedEdits { confirmClose = true } else { dismiss() } } label: { Image(systemName: "xmark") }
                .accessibilityLabel(t("关闭", "Close"))
                .keyboardShortcut(.escape, modifiers: [])
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .accessibilityLabel(t("撤销", "Undo"))
                .disabled(!model.controller.document.canUndo)
                .keyboardShortcut("z", modifiers: .command)
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .accessibilityLabel(t("重做", "Redo"))
                .disabled(!model.controller.document.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            Button { shareURL = model.shareFile() } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel(t("分享", "Share"))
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
            if model.eyedropper != nil {
                eyedropperBar
            } else if tool == .mosaic || tool == .blur {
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
            if model.eyedropper == nil, tool?.usesColor ?? true {
                ForEach(Array(RGBA.presets.enumerated()), id: \.offset) { _, color in
                    let selected = model.style.color == color
                    Circle().fill(Color(red: color.r, green: color.g, blue: color.b))
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary, lineWidth: selected ? 2.5 : 0).padding(-3))
                        .onTapGesture { var s = model.style; s.color = color; model.style = s }
                }
            }
            if model.eyedropper != nil {
                EmptyView()
            } else if let tool, [.text, .counter].contains(tool) {
                styleSlider(\.fontSize, in: 10...48, label: t("字号", "Font size"))
            } else if let tool, ![.spotlight, .crop, .magnifier, .measure].contains(tool) {
                styleSlider(\.lineWidth, in: [.mosaic, .blur, .highlighter].contains(tool) ? 6...48 : 1...12,
                            label: t("粗细", "Thickness"))
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 14).frame(height: 44)
    }

    /// 取色时的样式栏：复制哪种格式、刚取到的颜色。
    @ViewBuilder private var eyedropperBar: some View {
        Picker("", selection: Binding(get: { ColorFormat.current }, set: { ColorFormat.current = $0; model.objectWillChange.send() })) {
            ForEach(ColorFormat.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented).frame(width: 170)
        if let color = model.pickedColor {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: Double(color.r) / 255, green: Double(color.g) / 255, blue: Double(color.b) / 255))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.2)))
                .frame(width: 26, height: 26)
            Text(ColorFormat.current.string(color)).font(.caption.monospaced()).lineLimit(1).minimumScaleFactor(0.6)
                .textSelection(.enabled)
        }
        Spacer(minLength: 0)
    }

    /// 拖滑块：一次拖动只算一步撤销。
    private func styleSlider(_ key: WritableKeyPath<AnnotationStyle, CGFloat>, in range: ClosedRange<CGFloat>,
                             label: String) -> some View {
        Slider(value: Binding(get: { min(max(model.style[keyPath: key], range.lowerBound), range.upperBound) },
                              set: { var s = model.style; s[keyPath: key] = $0; model.dragStyle(s) }),
               in: range) { editing in if !editing { model.endStyleDrag() } }
            .accessibilityLabel(label)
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
        let selected = model.eyedropper == nil && model.tool == tool
        return Button { model.tool = tool } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18))
                Text(title).font(.system(size: 10))
            }
            .frame(width: 54, height: 50)
            // 有些图标会跟着语言变（「文字」在中文下会画成「格式」两个字），统一用英文那一版。
            .environment(\.locale, Locale(identifier: "en"))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        // iPad 外接键盘：和 Mac 截图工具条一样按字母切工具（R 方框、A 箭头、M 马赛克……），V 切回「选择」。
        .keyboardShortcut(KeyEquivalent(tool?.letter ?? "v"), modifiers: [])
    }

    /// 按钮个数固定，选中标注时底栏不跳。
    private var actionBar: some View {
        HStack(spacing: 8) {
            actionButton("text.viewfinder", t("识别文字", "Text")) {
                if let image = model.export() { recognizeImage = IdentifiedImage(image: image) }
            }
            actionButton("eye.slash", t("自动打码", "Redact")) { Task { await model.autoRedact() } }
            actionButton("eyedropper", t("取色", "Color"), selected: model.eyedropper != nil) { model.toggleEyedropper() }
                .keyboardShortcut("c", modifiers: [])
            actionButton("sparkles", t("美化", "Beautify")) {
                if let image = model.export() { beautifyImage = IdentifiedImage(image: image) }
            }
            actionButton("trash", t("删除", "Delete"), role: .destructive) { model.deleteSelected() }
                .disabled(model.controller.selectedID == nil)
                .keyboardShortcut(.delete, modifiers: [])
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func actionButton(_ symbol: String, _ title: String, role: ButtonRole? = nil, selected: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 17)).frame(height: 20)
                Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .tint(selected ? Color.white : nil)
        .buttonStyle(.bordered)
        .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 14))
        .buttonBorderShape(.roundedRectangle(radius: 14))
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
