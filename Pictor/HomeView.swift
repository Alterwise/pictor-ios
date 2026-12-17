import Photos
import PictorCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 首页之上的全屏页面，同一时间只开一个：换成另一个时 SwiftUI 自己先关再开。
enum Screen: Identifiable {
    case editor(EditTarget)
    case stitch([CGImage])
    case compare(CompareJob)
    case video(URL)

    var id: String {
        switch self {
        case let .editor(target): return "editor-\(target.id)"
        case .stitch: return "stitch"
        case .compare: return "compare"
        case let .video(url): return "video-\(url.lastPathComponent)"
        }
    }
}

/// 首页：iOS 不能截别的 App 的屏，所以截图交给系统，Pictor 从这里接过来标注、打码、识别、美化、拼长图。
struct HomeView: View {
    @State private var screen: Screen?
    @State private var path: [HomeRoute] = []
    @State private var pick: PhotosPickerItem?
    @State private var stitchPicks: [PhotosPickerItem] = []
    @State private var comparePicks: [PhotosPickerItem] = []
    @State private var videoPick: PhotosPickerItem?
    @State private var sharedPair: [CGImage] = []
    @State private var message: String?
    @State private var showSettings = false
    @State private var loading = false
    @State private var demoDone = false
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var router = IntentRouter.shared
    @ObservedObject private var history = HistoryStore.shared

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("截完图，交给 Pictor", "Screenshot, then Pictor")).font(.title2.bold())
                        Text(t("用系统截图（侧边键 + 音量上键），再从这里打开，或者在截图、相册里点分享 › Pictor。",
                               "Take a screenshot (side + volume up), then open it here, or tap Share › Pictor in the screenshot or in Photos."))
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
                if !history.names.isEmpty { recentSection }
                Section {
                    PhotosPicker(selection: $stitchPicks, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .screenshots) {
                        row("rectangle.split.1x2", t("拼长图", "Stitch screenshots"),
                            t("按从上到下的顺序选几张有重叠的截图，自动拼成一张", "Pick overlapping screenshots top to bottom"))
                    }
                    PhotosPicker(selection: $comparePicks, maxSelectionCount: 2, selectionBehavior: .ordered, matching: .images) {
                        row("square.split.2x1", t("对比两张图", "Compare two images"),
                            t("并排、叠加调透明度、不同的地方标红", "Side by side, overlay, or differences in red"))
                    }
                    PhotosPicker(selection: $videoPick, matching: .videos) {
                        row("film", t("录屏转 GIF", "Video to GIF"),
                            t("选一段录屏，剪掉头尾，转成 GIF 或另存一段视频", "Trim a screen recording, then make a GIF or save the clip"))
                    }
                    NavigationLink(value: HomeRoute.history) {
                        row("clock.arrow.circlepath", t("历史", "History"), t("完成、分享过的图都在这里，能按图里的文字搜", "Everything you finished or shared, searchable by text"))
                    }
                }
                if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            }
            .navigationTitle("Pictor")
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .history: HistoryView(onOpen: { open(.editor(EditTarget(image: $0))) },
                                           onCompare: { open(.compare(CompareJob(a: $0, b: $1))) })
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(t("设置", "Settings"))
                }
            }
            .overlay { if loading { ProgressView().controlSize(.large) } }
        }
        .fullScreenCover(item: $screen) { screen in
            switch screen {
            case let .editor(target): EditorView(target: target)
            case let .stitch(images): StitchView(images: images) { open(.editor(EditTarget(image: $0))) }
            case let .compare(job): CompareView(job: job)
            case let .video(url): VideoToolView(url: url)
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .confirmationDialog(t("收到两张图", "Two images received"), isPresented: Binding(get: { !sharedPair.isEmpty }, set: { if !$0 { sharedPair = [] } }),
                            titleVisibility: .visible) {
            let pair = sharedPair
            Button(t("拼长图", "Stitch")) { open(.stitch(pair)) }
            Button(t("对比", "Compare")) { if pair.count == 2 { open(.compare(CompareJob(a: pair[0], b: pair[1]))) } }
            Button(t("只标注第一张", "Annotate the first")) { if let first = pair.first { open(.editor(EditTarget(image: first))) } }
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            Task { if let image = await load(item) { open(.editor(EditTarget(image: image))) } }
        }
        .onChange(of: stitchPicks) { _, items in
            guard !items.isEmpty else { return }
            stitchPicks = []
            Task {
                let images = await loadAll(items)
                if images.count >= 2 { open(.stitch(images)) } else { message = t("至少选两张", "Pick at least two") }
            }
        }
        .onChange(of: comparePicks) { _, items in
            guard !items.isEmpty else { return }
            comparePicks = []
            Task {
                let images = await loadAll(items)
                if images.count == 2 { open(.compare(CompareJob(a: images[0], b: images[1]))) } else { message = t("要选两张", "Pick two images") }
            }
        }
        .onChange(of: videoPick) { _, item in
            guard let item else { return }
            videoPick = nil
            Task {
                loading = true
                let movie = try? await item.loadTransferable(type: PickedMovie.self)
                loading = false
                if let movie { open(.video(movie.url)) } else { message = t("读不出这段视频", "Couldn't read that video") }
            }
        }
        .onAppear(perform: openDemoIfAsked)
        .onChange(of: scenePhase) { _, phase in
            openDemoIfAsked()
            if phase == .active { takeInbox(); history.refresh() }
        }
        .onChange(of: router.request) { _, _ in handleRequest() }
        .task { handleRequest() }
    }

    /// 最近几张：横着滑，点一张接着标注。
    private var recentSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(history.names.prefix(10), id: \.self) { name in
                        Button { if let image = history.image(name) { open(.editor(EditTarget(image: image))) } } label: {
                            HistoryThumbnail(image: history.thumbnail(name)).frame(width: 74)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t("最近的截图", "Recent image"))
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            HStack {
                Text(t("最近", "Recent"))
                Spacer()
                NavigationLink(value: HomeRoute.history) { Text(t("全部", "All")).font(.subheadline) }
            }
        }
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

    /// 换一个全屏页面。正开着的编辑器里有没保存的标注，先存进历史，免得被顶掉白画。
    private func open(_ next: Screen) {
        message = nil
        if screen != nil, let editor = EditorModel.active, editor.stash() {
            message = t("刚才没保存的标注已存进历史", "Your unsaved annotations were kept in History")
        }
        screen = next
    }

    private func load(_ item: PhotosPickerItem) async -> CGImage? {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            message = t("读不出这张图", "Couldn't read that image")
            return nil
        }
        return Output.upright(image)
    }

    private func loadAll(_ items: [PhotosPickerItem]) async -> [CGImage] {
        loading = true
        defer { loading = false }
        var images: [CGImage] = []
        for item in items { if let image = await load(item) { images.append(image) } }
        return images
    }

    private func paste() {
        guard let image = UIPasteboard.general.image, let cg = Output.upright(image) else {
            message = t("剪贴板里没有图", "No image on the clipboard")
            return
        }
        open(.editor(EditTarget(image: cg)))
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
        if let data, let image = UIImage(data: data), let cg = Output.upright(image) { open(.editor(EditTarget(image: cg))) }
    }

    /// 快捷指令、小组件、分享扩展传来的事。
    private func handleRequest() {
        guard let request = router.request else { return }
        router.request = nil
        switch request {
        case .latestScreenshot:
            Task { await openLatestScreenshot() }
        case let .image(data):
            if let image = UIImage(data: data), let cg = Output.upright(image) { open(.editor(EditTarget(image: cg))) }
        case let .link(link):
            switch link {
            case .latestScreenshot: Task { await openLatestScreenshot() }
            case .inbox: takeInbox()
            case .library: screen = nil; path = [.history]
            case let .history(name):
                if let image = history.image(name) { open(.editor(EditTarget(image: image))) } else { path = [.history] }
            }
        }
    }

    /// 分享扩展放进收件箱的东西：录屏去转 GIF；图一张直接标注，两张问拼长图还是对比，更多张拼长图。
    private func takeInbox() {
        let inbox = AppGroup.inbox
        let files = inbox.latest()
        guard !files.isEmpty else { return }
        if let movie = files.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .movie) == true }) {
            // 收件箱马上要清掉，先拷到临时文件夹。
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("pictor-\(UUID().uuidString).\(movie.pathExtension)")
            let copied = (try? FileManager.default.copyItem(at: movie, to: copy)) != nil
            inbox.clear(files)
            if copied { open(.video(copy)) } else { message = t("读不出这段视频", "Couldn't read that video") }
            return
        }
        let images = files.compactMap { url -> CGImage? in
            guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
            return Output.upright(image)
        }
        inbox.clear(files)
        switch images.count {
        case 0: message = t("收到的东西不是图片", "What was shared isn't an image")
        case 1: open(.editor(EditTarget(image: images[0])))
        case 2: sharedPair = images
        default: open(.stitch(images))
        }
    }

    /// 模拟器自测用：启动参数 -demo 打开示例图，-demo-stitch 拼三张示例截图，-demo-compare 对比两张示例图，
    /// -demo-history 打开历史，-demo-gif 拿一段示例录屏转 GIF。
    private func openDemoIfAsked() {
        let args = ProcessInfo.processInfo.arguments
        let demos = ["-demo", "-demo-stitch", "-demo-compare", "-demo-history", "-demo-gif"]
        guard demos.contains(where: args.contains), !demoDone, scenePhase == .active else { return }
        demoDone = true
        // 等 App 进了前台、首页进了窗口再弹全屏，不然冷启动时弹了会白屏或弹不出来。
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if args.contains("-demo"), let image = SampleImages.chat() {
                open(.editor(EditTarget(image: image)))
            } else if args.contains("-demo-stitch") {
                open(.stitch(SampleImages.scrollFrames()))
            } else if args.contains("-demo-compare"), let (a, b) = SampleImages.comparePair() {
                open(.compare(CompareJob(a: a, b: b)))
            } else if args.contains("-demo-gif"), let url = await SampleImages.recording() {
                open(.video(url))
            } else if args.contains("-demo-history") {
                path = [.history]
            }
        }
    }
}

enum HomeRoute: Hashable {
    case history
}

/// 设置：导出格式、关于。
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var format = ExportFormat.current
    @State private var corners = CornerStyle.current
    @State private var colorFormat = ColorFormat.current
    @State private var historyEnabled = HistorySettings.enabled
    @State private var historyDays = HistorySettings.days
    @State private var confirmClear = false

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
                    Toggle(t("记录历史", "Keep history"), isOn: $historyEnabled)
                        .onChange(of: historyEnabled) { _, value in HistorySettings.enabled = value }
                    Picker(t("保留", "Keep for"), selection: $historyDays) {
                        Text(t("一直留着", "Forever")).tag(0)
                        Text(t("7 天", "7 days")).tag(7)
                        Text(t("30 天", "30 days")).tag(30)
                        Text(t("90 天", "90 days")).tag(90)
                    }
                    .disabled(!historyEnabled)
                    .onChange(of: historyDays) { _, value in HistorySettings.days = value; HistoryStore.shared.applyRetention() }
                    Button(t("清空历史", "Clear history"), role: .destructive) { confirmClear = true }
                        .disabled(HistoryStore.shared.names.isEmpty)
                } header: {
                    Text(t("历史", "History"))
                } footer: {
                    Text(t("完成、分享、美化过的图在 Pictor 里留一份（只在这台设备上），后台识别文字，能按文字搜；小组件显示最近几张。",
                           "Images you finish, share or beautify are kept in Pictor on this device, with their text indexed for search; the widget shows the latest ones."))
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
                    Link(t("源代码（MIT）", "Source code (MIT)"), destination: URL(string: "https://github.com/Alterwise/pictor-ios")!)
                    if !L10n.isChinese {
                        Link("X @neo_yanxiao", destination: URL(string: "https://x.com/neo_yanxiao")!)
                    }
                }
            }
            .confirmationDialog(t("清空历史里的 \(HistoryStore.shared.names.count) 张图？删了不能恢复，相册里存过的不受影响。",
                                  "Delete all \(HistoryStore.shared.names.count) images in History? This can't be undone. Copies in Photos stay."),
                                isPresented: $confirmClear, titleVisibility: .visible) {
                Button(t("清空", "Delete all"), role: .destructive) { HistoryStore.shared.deleteAll() }
            }
            .navigationTitle(t("设置", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("好", "Done")) { dismiss() } } }
        }
    }
}
