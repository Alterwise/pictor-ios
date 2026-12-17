import AVKit
import ImageIO
import Photos
import PictorCore
import PictorRender
import SwiftUI
import UniformTypeIdentifiers

/// 从相册选的录屏：拷到临时文件夹再用（相册给的文件用完就没了）。
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("pictor-\(UUID().uuidString).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// 录屏转 GIF、剪头尾：系统录屏（控制中心）录完，在这里拖两头选一段，转成 GIF 或另存一段视频。
/// 取帧计划用 PictorCore 的 GifPlan（和 Mac 版录屏转 GIF 同一套）。
struct VideoToolView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var duration: Double = 0
    @State private var size: CGSize = .zero
    @State private var start: Double = 0
    @State private var end: Double = 0
    @State private var thumbs: [CGImage] = []
    @State private var player = AVPlayer()
    @AppStorage("gif.fps") private var fps = 15
    @AppStorage("gif.maxSide") private var maxSide = 720
    @State private var work: Task<Void, Never>?
    @State private var progress: Double?
    @State private var result: VideoResult?
    @State private var failure: String?

    private var plan: GifPlan {
        GifPlan.make(duration: end - start, fps: fps, sourceWidth: Int(size.width), sourceHeight: Int(size.height), maxSide: maxSide)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VideoPlayer(player: player)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                if duration > 0 {
                    TrimBar(duration: duration, thumbs: thumbs, start: $start, end: $end) { seek(to: $0) }
                        .frame(height: 56)
                    HStack {
                        Text(DurationText.clock(start)).monospacedDigit()
                        Spacer()
                        Text(t("留下 \(String(format: "%.1f", end - start)) 秒", "\(String(format: "%.1f", end - start)) s kept")).bold()
                        Spacer()
                        Text(DurationText.clock(end)).monospacedDigit()
                    }
                    .font(.caption)
                    options
                } else if let failure {
                    Text(failure).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .padding(14)
            .navigationTitle(t("录屏转 GIF", "Video to GIF"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("关闭", "Close")) { work?.cancel(); dismiss() } } }
            .overlay { if let progress { progressView(progress) } }
            .sheet(item: $result) { VideoResultView(result: $0) }
        }
        .task { await load() }
        .onDisappear { player.pause() }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { _ in
            seek(to: start)
            player.play()
        }
        .onChange(of: end) { _, value in player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: value, preferredTimescale: 600) }
    }

    private var options: some View {
        VStack(spacing: 12) {
            Picker(t("帧率", "Frame rate"), selection: $fps) {
                Text(t("每秒 10 帧", "10 fps")).tag(10)
                Text(t("15 帧", "15 fps")).tag(15)
                Text(t("20 帧", "20 fps")).tag(20)
            }.pickerStyle(.segmented)
            Picker(t("大小", "Size"), selection: $maxSide) {
                Text(t("小", "Small")).tag(480)
                Text(t("中", "Medium")).tag(720)
                Text(t("大", "Large")).tag(1080)
            }.pickerStyle(.segmented)
            Text(gifSummary)
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                Button { run(gif: false) } label: { Label(t("存剪好的视频", "Save trimmed video"), systemImage: "scissors").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { run(gif: true) } label: { Label(t("转成 GIF", "Make GIF"), systemImage: "photo.stack").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
    }

    private var gifSummary: String {
        let summary = t("GIF：\(plan.frameTimes.count) 帧，\(plan.width) × \(plan.height)",
                        "GIF: \(plan.frameTimes.count) frames, \(plan.width) × \(plan.height)")
        return end - start > 20 ? summary + t("。超过 20 秒的 GIF 会很大，建议剪短", ". GIFs over 20 s get large; consider trimming") : summary
    }

    private func progressView(_ value: Double) -> some View {
        VStack(spacing: 12) {
            ProgressView(value: value).frame(width: 200)
            Text(t("正在处理… \(Int(value * 100))%", "Working… \(Int(value * 100))%")).font(.callout.monospacedDigit())
            Button(t("取消", "Cancel")) { work?.cancel() }
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func load() async {
        do {
            let info = try await VideoTools.info(url)
            guard info.duration > 0 else { throw VideoTools.Failure.noVideo }
            duration = info.duration
            size = info.size
            end = info.duration
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            player.isMuted = true
            player.play()
            thumbs = await VideoTools.thumbnails(url, count: 10, maxSide: 120)
        } catch {
            failure = t("读不出这段视频", "Couldn't read this video")
        }
    }

    private func seek(to time: Double) {
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func run(gif: Bool) {
        player.pause()
        let range = start...end, fps = fps, maxSide = maxSide, url = url
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(
            Output.fileName(ext: gif ? "gif" : "mp4"))
        progress = 0
        work = Task {
            do {
                if gif {
                    try await VideoTools.makeGIF(from: url, range: range, fps: fps, maxSide: maxSide, to: output) { value in
                        Task { @MainActor in if progress != nil { progress = value } }
                    }
                } else {
                    try await VideoTools.trim(url, range: range, to: output)
                }
                result = VideoResult(url: output, isGIF: gif)
            } catch is CancellationError {
            } catch {
                failure = t("没做成：\(error.localizedDescription)", "Failed: \(error.localizedDescription)")
            }
            progress = nil
        }
    }
}

/// 剪头尾的时间条：一排缩略图，两头的黄色把手拖动选一段，拖的时候预览跟着跳。
struct TrimBar: View {
    let duration: Double
    let thumbs: [CGImage]
    @Binding var start: Double
    @Binding var end: Double
    let onScrub: (Double) -> Void
    private let handle: CGFloat = 16

    var body: some View {
        GeometryReader { geometry in
            let track = max(1, geometry.size.width - handle * 2)
            let x = { (time: Double) in handle + CGFloat(time / duration) * track }
            let time = { (position: CGFloat) in min(max(0, Double((position - handle) / track) * duration), duration) }
            // 最短留 0.2 秒。
            let gap = min(0.2, duration)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(thumbs.indices, id: \.self) { i in
                        Image(decorative: thumbs[i], scale: 1).resizable().scaledToFill()
                            .frame(width: track / CGFloat(max(1, thumbs.count)), height: geometry.size.height).clipped()
                    }
                }
                .frame(width: track, height: geometry.size.height, alignment: .leading)
                .background(Color(.secondarySystemBackground))
                .offset(x: handle)
                Color.black.opacity(0.55).frame(width: max(0, x(start) - handle)).offset(x: handle)
                Color.black.opacity(0.55).frame(width: max(0, handle + track - x(end))).offset(x: x(end))
                RoundedRectangle(cornerRadius: 4).stroke(Color.yellow, lineWidth: 3)
                    .frame(width: max(0, x(end) - x(start)), height: geometry.size.height).offset(x: x(start))
                grip("chevron.compact.left").offset(x: x(start) - handle)
                    .gesture(DragGesture(coordinateSpace: .named("trim")).onChanged { value in
                        start = min(time(value.location.x + handle / 2), end - gap)
                        onScrub(start)
                    })
                    .accessibilityElement().accessibilityLabel(t("开头", "Start"))
                    .accessibilityValue(DurationText.clock(start))
                    .accessibilityAdjustableAction { direction in
                        start = direction == .increment ? min(start + 0.5, end - gap) : max(0, start - 0.5)
                    }
                grip("chevron.compact.right").offset(x: x(end))
                    .gesture(DragGesture(coordinateSpace: .named("trim")).onChanged { value in
                        end = max(time(value.location.x - handle / 2), start + gap)
                        onScrub(end)
                    })
                    .accessibilityElement().accessibilityLabel(t("结尾", "End"))
                    .accessibilityValue(DurationText.clock(end))
                    .accessibilityAdjustableAction { direction in
                        end = direction == .increment ? min(duration, end + 0.5) : max(start + gap, end - 0.5)
                    }
            }
            .coordinateSpace(name: "trim")
        }
    }

    private func grip(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(Color.yellow)
            .frame(width: handle)
            .overlay(Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(.black))
            .contentShape(Rectangle().inset(by: -12))
    }
}

struct VideoResult: Identifiable {
    let url: URL
    let isGIF: Bool
    var id: URL { url }
}

/// 做好的 GIF / 视频：预览、大小，存相册、复制（GIF）、分享。
struct VideoResultView: View {
    let result: VideoResult
    @Environment(\.dismiss) private var dismiss
    @State private var note: String?
    @State private var sharing = false

    private var bytes: String {
        let size = (try? FileManager.default.attributesOfItem(atPath: result.url.path)[.size] as? Int) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Group {
                    if result.isGIF { AnimatedImage(url: result.url) } else { VideoPlayer(player: AVPlayer(url: result.url)) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                Text(result.isGIF ? "GIF · \(bytes)" : t("视频 · \(bytes)", "Video · \(bytes)")).font(.callout.monospacedDigit())
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                HStack(spacing: 12) {
                    if result.isGIF {
                        Button(t("复制", "Copy")) {
                            if let data = try? Data(contentsOf: result.url) {
                                UIPasteboard.general.setData(data, forPasteboardType: UTType.gif.identifier)
                                note = t("已复制，可以直接粘贴到聊天里", "Copied; paste it into a chat")
                            }
                        }.buttonStyle(.bordered)
                    }
                    Button(t("分享", "Share")) { sharing = true }.buttonStyle(.bordered)
                    Button(t("存相册", "Save to Photos")) { Task { await save() } }.buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
            .padding(14)
            .navigationTitle(result.isGIF ? "GIF" : t("剪好的视频", "Trimmed video"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("好", "Done")) { dismiss() } } }
            .sheet(isPresented: $sharing) { ShareSheet(items: [result.url]) }
        }
    }

    private func save() async {
        let saved: Bool
        if result.isGIF, let data = try? Data(contentsOf: result.url) {
            saved = await Output.saveToPhotos(data)
        } else {
            saved = await Output.saveVideoToPhotos(result.url)
        }
        note = saved ? t("已存入相册", "Saved to Photos") : t("没存成：没有相册权限", "Not saved: no Photos access")
    }
}

/// 播放 GIF。
struct AnimatedImage: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return view }
        var frames: [UIImage] = []
        var total = 0.0
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            total += (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? 0.1
            frames.append(UIImage(cgImage: image))
        }
        view.image = UIImage.animatedImage(with: frames, duration: max(0.1, total))
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {}
}
