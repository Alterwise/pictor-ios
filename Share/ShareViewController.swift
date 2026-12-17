import PictorCore
import UIKit
import UniformTypeIdentifiers

/// 分享扩展：系统截图编辑器、相册里点分享 › Pictor，把图放进和 App 共用的收件箱，再打开 Pictor 接着标注。
/// 一张直接进编辑器；两张 App 里问拼长图还是对比；更多张拼长图。
final class ShareViewController: UIViewController {
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let button = UIButton(configuration: .filled())

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = t("正在交给 Pictor…", "Sending to Pictor…")
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .preferredFont(forTextStyle: .body)
        button.configuration?.title = t("好", "OK")
        button.isHidden = true
        button.addAction(UIAction { [weak self] _ in self?.finish() }, for: .primaryActionTriggered)
        spinner.startAnimating()
        let stack = UIStackView(arrangedSubviews: [spinner, label, button])
        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
        Task { await hand() }
    }

    private func hand() async {
        guard let folder = AppGroup.shared else {
            show(t("Pictor 的共用文件夹不可用（App Group 没签上），先打开 Pictor 再从相册选图。",
                   "Pictor's shared folder isn't available (App Group not signed). Open Pictor and choose the image there."))
            return
        }
        let attachments = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let inbox = SharedInbox(folder: folder.appendingPathComponent("Inbox", isDirectory: true))
        // 录屏：直接拷文件（可能很大），App 里去转 GIF。
        if let movie = attachments.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier) }) {
            do {
                try await Self.copyMovie(movie, into: inbox)
            } catch {
                show(t("没放进去：\(error.localizedDescription)", "Couldn't hand it over: \(error.localizedDescription)"))
                return
            }
            if await openPictor() { finish() } else { show(t("已经交给 Pictor，打开 Pictor 就能接着转 GIF。", "Handed over. Open Pictor to make the GIF.")) }
            return
        }
        let providers = attachments.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
        var files: [(data: Data, ext: String)] = []
        for provider in providers.prefix(12) {
            if let file = await Self.load(provider) { files.append(file) }
        }
        guard !files.isEmpty else {
            show(t("没收到能打开的图。", "There's no image Pictor can open."))
            return
        }
        do {
            try inbox.put(files)
        } catch {
            show(t("没放进去：\(error.localizedDescription)", "Couldn't hand it over: \(error.localizedDescription)"))
            return
        }
        if await openPictor() {
            finish()
        } else {
            show(t("已经交给 Pictor，打开 Pictor 就能接着标注。", "Handed over. Open Pictor to keep editing."))
        }
    }

    /// 系统给的视频文件只在回调里有效，在回调里拷进收件箱。
    private static func copyMovie(_ provider: NSItemProvider, into inbox: SharedInbox) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, error in
                guard let url else { return continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
                do {
                    try inbox.put(copying: [url])
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 读一张图：别的 App 给的可能是文件、图片对象或者数据。
    private static func load(_ provider: NSItemProvider) async -> (data: Data, ext: String)? {
        let type = provider.registeredTypeIdentifiers.compactMap(UTType.init).first { $0.conforms(to: .image) } ?? .image
        let item = try? await provider.loadItem(forTypeIdentifier: type.identifier)
        let fallbackExt = type.preferredFilenameExtension ?? "png"
        switch item {
        case let url as URL:
            guard let data = try? Data(contentsOf: url) else { return nil }
            return (data, url.pathExtension.isEmpty ? fallbackExt : url.pathExtension)
        case let image as UIImage:
            return image.pngData().map { ($0, "png") }
        case let data as Data:
            return (data, fallbackExt)
        default:
            return nil
        }
    }

    /// 扩展里没有 UIApplication.shared：顺着响应链找到 App 本身，让它打开 pictor://inbox。
    private func openPictor() async -> Bool {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                return await withCheckedContinuation { continuation in
                    application.open(PictorLink.inbox.url, options: [:]) { continuation.resume(returning: $0) }
                }
            }
            responder = current.next
        }
        return false
    }

    private func show(_ message: String) {
        spinner.stopAnimating()
        spinner.isHidden = true
        label.text = message
        button.isHidden = false
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
