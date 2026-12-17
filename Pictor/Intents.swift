import AppIntents
import Foundation
import PictorCore

/// 快捷指令把要做的事交给首页：打开最近一张截图，或者打开传进来的图。
@MainActor
final class IntentRouter: ObservableObject {
    static let shared = IntentRouter()
    enum Request: Equatable {
        case latestScreenshot
        case image(Data)
        /// 小组件、分享扩展发来的 pictor:// 链接。
        case link(PictorLink)
    }
    @Published var request: Request?
}

/// 「标注最近一张截图」：可以在 设置 › 辅助功能 › 触控 › 轻点背面 里绑上，截完图轻点两下手机背面就进 Pictor。
/// 快捷指令的标题在编译时提取，只能写死成字面量，这里用中文。
struct AnnotateLatestScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "标注最近一张截图"
    static var description = IntentDescription("打开相册里最新的截图，直接进 Pictor 标注。")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run { IntentRouter.shared.request = .latestScreenshot }
        return .result()
    }
}

/// 「用 Pictor 标注图片」：在快捷指令里把一张图（比如「截屏」动作的结果）传进来打开。
struct AnnotateImageIntent: AppIntent {
    static var title: LocalizedStringResource = "用 Pictor 标注图片"
    static var description = IntentDescription("把一张图交给 Pictor 打开标注。")
    static var openAppWhenRun = true

    @Parameter(title: "图片", supportedContentTypes: [.image])
    var image: IntentFile

    func perform() async throws -> some IntentResult {
        let data = image.data
        await MainActor.run { IntentRouter.shared.request = .image(data) }
        return .result()
    }
}

/// 装好就出现在快捷指令 App 里，不用自己建。
struct PictorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AnnotateLatestScreenshotIntent(),
                    phrases: ["用 \(.applicationName) 标注最近一张截图", "\(.applicationName) 标注截图"],
                    shortTitle: "标注最近截图", systemImageName: "camera.viewfinder")
    }
}
