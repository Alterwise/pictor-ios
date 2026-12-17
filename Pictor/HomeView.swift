import Photos
import PictorCore
import PhotosUI
import SwiftUI

/// 首页：iOS 不能截别的 App 的屏，所以截图交给系统，Pictor 从这里接过来标注、打码、识别、美化、拼长图。
struct HomeView: View {
    @State private var editing: EditTarget?
    @State private var stitching: StitchJob?
    @State private var pick: PhotosPickerItem?
    @State private var stitchPicks: [PhotosPickerItem] = []
    @State private var message: String?
    @State private var showSettings = false
    @State private var loading = false
    @State private var demoDone = false
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var router = IntentRouter.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("截完图，交给 Pictor", "Screenshot, then Pictor")).font(.title2.bold())
                        Text(t("用系统截图（侧边键 + 音量上键），再从这里打开：标注、打码、识别文字、美化、拼长图。",
                               "Take a screenshot (side + volume up), then open it here to annotate, redact, recognize text, beautify or stitch."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                }
                Section {
                    Button { Task { await openLatestScreenshot() } } label: {
                        row("camera.viewfinder", t("最近一张截图", "Latest screenshot"), t("直接打开相册里最新的截图", "Open the newest screenshot in Photos"))
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        row("photo.on.rectangle", t("从相册选图", "Choose from Photos"), t("任意一张图都能标注", "Annotate any image"))
                    }
                    Button { paste() } label: {
                        row("doc.on.clipboard", t("粘贴", "Paste"), t("用剪贴板里的图", "Use the image on the clipboard"))
                    }
                }
                Section {
                    PhotosPicker(selection: $stitchPicks, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .screenshots) {
                        row("rectangle.split.1x2", t("拼长图", "Stitch screenshots"),
                            t("按从上到下的顺序选几张有重叠的截图，自动拼成一张", "Pick overlapping screenshots top to bottom"))
                    }
                }
                if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            }
            .navigationTitle("Pictor")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(t("设置", "Settings"))
                }
            }
            .overlay { if loading { ProgressView().controlSize(.large) } }
        }
        .fullScreenCover(item: $editing) { EditorView(target: $0) }
        .fullScreenCover(item: $stitching) { job in
            StitchView(images: job.images) { image in
                stitching = nil
                Task { try? await Task.sleep(for: .milliseconds(400)); editing = EditTarget(image: image) }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            Task { if let image = await load(item) { editing = EditTarget(image: image) } }
        }
        .onChange(of: stitchPicks) { _, items in
            guard !items.isEmpty else { return }
            stitchPicks = []
            Task {
                loading = true
                var images: [CGImage] = []
                for item in items { if let image = await load(item) { images.append(image) } }
                loading = false
                if images.count >= 2 { stitching = StitchJob(images: images) } else { message = t("至少选两张", "Pick at least two") }
            }
        }
        .onAppear(perform: openDemoIfAsked)
        .onChange(of: scenePhase) { _, _ in openDemoIfAsked() }
        .onChange(of: router.request) { _, _ in handleIntent() }
        .task { handleIntent() }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).frame(width: 30).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4)
    }

    private func load(_ item: PhotosPickerItem) async -> CGImage? {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            message = t("读不出这张图", "Couldn't read that image")
            return nil
        }
        return Output.upright(image)
    }

    private func paste() {
        guard let image = UIPasteboard.general.image, let cg = Output.upright(image) else {
            message = t("剪贴板里没有图", "No image on the clipboard")
            return
        }
        editing = EditTarget(image: cg)
    }

    /// 最近一张截图：要相册读取权限；没给就提示改用「从相册选图」（选图不要权限）。
    private func openLatestScreenshot() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            message = t("没有相册读取权限：可以在系统设置 › Pictor › 照片 里打开，或者用「从相册选图」（不用权限）",
                        "No Photos access. Allow it in Settings › Pictor › Photos, or use Choose from Photos (no permission needed).")
            return
        }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else {
            message = t("相册里还没有截图", "No screenshots in Photos yet")
            return
        }
        let request = PHImageRequestOptions()
        request.isNetworkAccessAllowed = true
        request.deliveryMode = .highQualityFormat
        loading = true
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: request) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        loading = false
        if let data, let image = UIImage(data: data), let cg = Output.upright(image) { editing = EditTarget(image: cg) }
    }

    /// 快捷指令传来的事：打开最近一张截图，或者打开传进来的图。
    private func handleIntent() {
        guard let request = router.request else { return }
        router.request = nil
        switch request {
        case .latestScreenshot:
            Task { await openLatestScreenshot() }
        case let .image(data):
            if let image = UIImage(data: data), let cg = Output.upright(image) { editing = EditTarget(image: cg) }
        }
    }

    /// 模拟器自测用：启动参数 -demo 直接打开示例图，-demo-stitch 拼三张示例截图。
    private func openDemoIfAsked() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demo") || args.contains("-demo-stitch"), !demoDone, scenePhase == .active else { return }
        demoDone = true
        // 等 App 进了前台、首页进了窗口再弹全屏，不然冷启动时弹了会白屏或弹不出来。
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if args.contains("-demo"), editing == nil, let image = SampleImages.chat() {
                editing = EditTarget(image: image)
            } else if args.contains("-demo-stitch"), stitching == nil {
                stitching = StitchJob(images: SampleImages.scrollFrames())
            }
        }
    }
}

struct StitchJob: Identifiable {
    let id = UUID()
    let images: [CGImage]
}

/// 设置：导出格式、关于。
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var format = ExportFormat.current
    @State private var corners = CornerStyle.current
    @State private var colorFormat = ColorFormat.current

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(t("保存格式", "Format"), selection: $format) {
                        ForEach(ExportFormat.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: format) { _, value in ExportFormat.current = value }
                } footer: {
                    Text(t("存相册、分享时用这个格式；JPG 和 HEIC 质量 90%。", "Used when saving and sharing; JPG and HEIC at 90% quality."))
                }
                Section {
                    Picker(t("取色格式", "Color format"), selection: $colorFormat) {
                        ForEach(ColorFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .onChange(of: colorFormat) { _, value in ColorFormat.current = value }
                } footer: {
                    Text(t("编辑器里的「取色」松手时复制这种格式。", "What the eyedropper copies when you lift your finger."))
                }
                Section {
                    Picker(t("截图边角", "Screenshot corners"), selection: $corners) {
                        Text(t("原样", "As captured")).tag(CornerStyle.original)
                        Text(t("圆角", "Rounded")).tag(CornerStyle.rounded)
                    }
                    .onChange(of: corners) { _, value in CornerStyle.current = value }
                } footer: {
                    Text(t("圆角：打开的图切成 12 点圆角，圆角外透明（存 JPG 时是黑色，建议配 PNG）。",
                           "Rounded: opened images get 12 pt rounded corners, transparent outside (use PNG; JPG fills them black)."))
                }
                Section(t("关于", "About")) {
                    LabeledContent(t("版本", "Version"),
                                   value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Link(t("源代码（MIT）", "Source code (MIT)"), destination: URL(string: "https://github.com/Alterwise/pictor")!)
                    if !L10n.isChinese {
                        Link("X @neo_yanxiao", destination: URL(string: "https://x.com/neo_yanxiao")!)
                    }
                }
            }
            .navigationTitle(t("设置", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("好", "Done")) { dismiss() } } }
        }
    }
}
