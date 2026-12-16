import PictorCore
import PictorRender
import SwiftUI
import Translation

/// 识别面板：识别文字（自动复制，可改）、中英互译、二维码。
struct RecognizeView: View {
    let image: CGImage
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var loading = true
    @State private var codes: [String] = []
    @State private var translated = ""
    @State private var target = ""
    @State private var config: TranslationSession.Configuration?
    @State private var note: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(t("识别出的文字（已复制，可改）", "Recognized text (copied, editable)")) {
                    if loading {
                        ProgressView()
                    } else {
                        TextEditor(text: $text).frame(minHeight: 160).font(.body)
                        Button(t("复制", "Copy")) { UIPasteboard.general.string = text; note = t("已复制", "Copied") }
                    }
                }
                Section(t("翻译（中英互译）", "Translate (Chinese ⇄ English)")) {
                    Picker(t("译成", "Into"), selection: $target) {
                        Text(t("自动", "Auto")).tag("")
                        Text(t("中文", "Chinese")).tag(TranslationDirection.chinese)
                        Text(t("英文", "English")).tag(TranslationDirection.english)
                    }
                    Button(t("翻译", "Translate")) { translate() }.disabled(text.isEmpty)
                    if !translated.isEmpty {
                        Text(translated).textSelection(.enabled)
                        Button(t("复制译文", "Copy translation")) { UIPasteboard.general.string = translated }
                    }
                }
                if !codes.isEmpty {
                    Section(t("二维码 / 条形码", "QR / barcodes")) {
                        ForEach(codes, id: \.self) { code in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(code).textSelection(.enabled)
                                HStack {
                                    if case let .link(url) = QRContent.classify(code) {
                                        Link(t("打开链接", "Open link"), destination: url)
                                    }
                                    Spacer()
                                    Button(t("复制内容", "Copy")) { UIPasteboard.general.string = code }
                                }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle(t("识别文字", "Recognize Text"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("好", "Done")) { dismiss() } } }
        }
        .task {
            let lines = await TextRecognizer.recognize(image)
            text = TextRecognizer.text(of: lines)
            codes = await TextRecognizer.barcodes(in: image)
            loading = false
            if !text.isEmpty { UIPasteboard.general.string = text }
            if text.isEmpty { note = t("没认出文字", "No text found") }
        }
        .translationTask(config) { session in
            do {
                translated = try await session.translate(text).targetText
                UIPasteboard.general.string = translated
                note = t("译文已复制", "Translation copied")
            } catch {
                note = t("翻译没成功：第一次要在系统弹窗里下载中文和英文语言包，下载后再点「翻译」",
                         "Translation failed. The first time, download the Chinese and English packs in the system prompt, then tap Translate again.")
            }
        }
    }

    private func translate() {
        guard let pair = TranslationDirection.pair(for: text, target: target.isEmpty ? nil : target) else {
            note = t("只支持中英互译", "Only Chinese ⇄ English is supported")
            return
        }
        let next = TranslationSession.Configuration(source: Locale.Language(identifier: pair.source),
                                                    target: Locale.Language(identifier: pair.target))
        if config == next { config?.invalidate() } else { config = next }
        note = nil
    }
}
