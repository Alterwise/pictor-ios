import CoreGraphics
import Foundation
import Testing
@testable import PictorCore

/// 敏感信息识别：六类的正例反例。手机号、密钥这类测试数据在运行时拼出来，
/// 免得源码里出现完整的号码或像真密钥的字符串（会被隐私扫描、代码托管的密钥扫描拦下）。
struct SensitiveDetectorTests {
    let mobile = "138" + "0013" + "8000"
    let at = "@"
    let githubToken = "ghp_" + String(repeating: "a1B2", count: 9)
    let awsKey = "AK" + "IA" + "ABCDEFGHIJKLMNOP"
    let jwt = "eyJ" + "hbGciOiJIUzI1NiJ9" + "." + "eyJzdWIiOiIxMjM0NTY3ODkwIn0" + "." + "dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"

    private func found(_ text: String, _ kinds: Set<SensitiveKind> = Set(SensitiveKind.allCases)) -> [String] {
        SensitiveDetector.matches(in: text, kinds: kinds).map { "\($0.kind.rawValue):\($0.text)" }
    }

    @Test func emails() {
        let email = "alice.w+test" + at + "mail.example.co"
        #expect(found("联系 \(email) 谢谢") == ["email:\(email)"])
        #expect(found("not an email: a@b").isEmpty)
    }

    @Test func mainlandMobileNumbers() {
        #expect(found("电话 \(mobile) 找我") == ["phone:\(mobile)"])
        #expect(found("+86 \(mobile)") == ["phone:+86 \(mobile)"])
        // 前后连着别的数字时不算（比如订单号的一部分）。
        #expect(found("订单 9\(mobile)7").filter { $0.hasPrefix("phone") }.isEmpty)
        // 以 12 开头的 11 位数不是手机号。
        #expect(found("12" + "345678901").filter { $0.hasPrefix("phone") }.isEmpty)
    }

    @Test func internationalNumbers() {
        #expect(found("call +1 415 555 0132 today") == ["phone:+1 415 555 0132"])
    }

    @Test func ipAddresses() {
        #expect(found("server 10.0.12.255 down") == ["ipAddress:10.0.12.255"])
        #expect(found("bad 300.1.1.1 and version 1.2.3").isEmpty)
        #expect(found("v6 2001:db8::8a2e:370:7334 ok") == ["ipAddress:2001:db8::8a2e:370:7334"])
        #expect(found("会议 12:30:45 开始").isEmpty)
    }

    @Test func secretsAndTokens() {
        #expect(found("token=\(githubToken)") == ["secret:\(githubToken)"])
        #expect(found("key \(awsKey) here") == ["secret:\(awsKey)"])
        #expect(found("Authorization: Bearer \(jwt)") == ["secret:\(jwt)"])
        let random = "Zx9" + String(repeating: "q7Lm2Vt", count: 5)
        #expect(found("secret: \(random)") == ["secret:\(random)"])
    }

    @Test func ordinaryLongWordsAreNotSecrets() {
        #expect(found("internationalization_and_localization_settings").isEmpty)
        #expect(found("Supercalifragilisticexpialidocious").isEmpty)
    }

    @Test func idCardNeedsAValidCheckDigit() {
        // 国家标准里的示例号码，校验位是 X。
        #expect(found("身份证 11010519491231002X") == ["idCard:11010519491231002X"])
        #expect(found("身份证 110105194912310021").filter { $0.hasPrefix("idCard") }.isEmpty)
    }

    @Test func bankCardNeedsLuhn() {
        #expect(found("卡号 4111 1111 1111 1111") == ["bankCard:4111 1111 1111 1111"])
        #expect(found("卡号 4111111111111112").filter { $0.hasPrefix("bankCard") }.isEmpty)
    }

    @Test func kindsCanBeTurnedOff() {
        let text = "a" + at + "b.org \(mobile)"
        #expect(found(text, [.phone]) == ["phone:\(mobile)"])
    }

    @Test func matchesAreInTextOrderWithoutOverlaps() {
        let email = "name" + at + "site.org"
        let text = "x \(awsKey) y \(email) z \(mobile)"
        #expect(found(text) == ["secret:\(awsKey)", "email:\(email)", "phone:\(mobile)"])
    }
}

struct QRContentTests {
    @Test func webLinksCanBeOpened() {
        #expect(QRContent.classify("https://example.org/a?b=1") == .link(URL(string: "https://example.org/a?b=1")!))
        #expect(QRContent.classify("www.example.org") == .link(URL(string: "https://www.example.org")!))
    }

    @Test func everythingElseIsText() {
        #expect(QRContent.classify("WIFI:S:home;T:WPA;P:secret;;") == .text("WIFI:S:home;T:WPA;P:secret;;"))
        #expect(QRContent.classify("javascript:alert(1)") == .text("javascript:alert(1)"))
        #expect(QRContent.classify("  hello  ") == .text("hello"))
    }
}

/// 识别结果按位置拼成行。框是左上原点的坐标。
struct TextLayoutTests {
    func frag(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 20) -> TextFragment {
        TextFragment(text: text, box: CGRect(x: x, y: y, width: w, height: h))
    }

    @Test func fragmentsOnTheSameLineAreJoinedLeftToRight() {
        let lines = TextLayout.join([frag("world", 120, 11, 60), frag("Hello", 10, 10, 60), frag("next", 10, 50, 40)])
        #expect(lines == "Hello world\nnext")
    }

    @Test func chineseNextToChineseHasNoSpace() {
        #expect(TextLayout.join([frag("截图", 10, 10, 40), frag("工具", 52, 10, 40)]) == "截图工具")
    }

    @Test func farApartChineseStillGetsASpace() {
        #expect(TextLayout.join([frag("左边", 10, 10, 40), frag("右边", 300, 10, 40)]) == "左边 右边")
    }
}

struct TranslationDirectionTests {
    private func pair(_ source: String, _ target: String) -> TranslationPair {
        TranslationPair(source: source, target: target)
    }

    @Test func chineseGoesToEnglishAndEnglishToChinese() {
        #expect(TranslationDirection.pair(for: "这是一个截图工具") == pair("zh-Hans", "en"))
        #expect(TranslationDirection.pair(for: "This is a screenshot tool") == pair("en", "zh-Hans"))
        #expect(TranslationDirection.pair(for: "设置 Settings 页面") == pair("zh-Hans", "en"))
    }

    @Test func traditionalChineseUsesTheSimplifiedPack() {
        #expect(TranslationDirection.pair(for: "這是一個截圖工具") == pair("zh-Hans", "en"))
    }

    @Test func otherLatinLanguagesUseTheEnglishPack() {
        #expect(TranslationDirection.pair(for: "Bonjour le monde, café crème") == pair("en", "zh-Hans"))
    }

    @Test func otherScriptsAreNotTranslated() {
        #expect(TranslationDirection.pair(for: "スクリーンショット") == nil)
        #expect(TranslationDirection.pair(for: "画面を撮影する") == nil)
        #expect(TranslationDirection.pair(for: "스크린샷 도구") == nil)
        #expect(TranslationDirection.pair(for: "Привет, мир") == nil)
        #expect(TranslationDirection.pair(for: "2026-12-13 22:50") == nil)
        #expect(TranslationDirection.pair(for: "   ") == nil)
    }

    @Test func chosenTargetDecidesTheDirection() {
        #expect(TranslationDirection.pair(for: "设置 Settings 页面", target: "zh-Hans") == pair("en", "zh-Hans"))
        #expect(TranslationDirection.pair(for: "This is a test", target: "en") == pair("zh-Hans", "en"))
    }

    @Test func unknownTargetMeansAutomatic() {
        #expect(TranslationDirection.pair(for: "这是一个截图工具", target: "ja") == pair("zh-Hans", "en"))
        #expect(TranslationDirection.isSupportedTarget("zh-Hans"))
        #expect(TranslationDirection.isSupportedTarget("en"))
        #expect(!TranslationDirection.isSupportedTarget("ja"))
    }
}

struct ColorFormatTests {
    @Test func threeFormats() {
        let c = RGB8(r: 255, g: 87, b: 51)
        #expect(ColorFormat.hex.string(c) == "#FF5733")
        #expect(ColorFormat.rgb.string(c) == "rgb(255, 87, 51)")
        #expect(ColorFormat.hsl.string(c) == "hsl(11, 100%, 60%)")
        #expect(ColorFormat.hsl.string(RGB8(r: 128, g: 128, b: 128)) == "hsl(0, 0%, 50%)")
    }

    @Test func otherFormatIsTheNextOne() {
        #expect(ColorFormat.hex.alternate == .rgb)
        #expect(ColorFormat.rgb.alternate == .hex)
        #expect(ColorFormat.hsl.alternate == .hex)
    }
}

struct HistoryIndexTests {
    let base = Date(timeIntervalSince1970: 1_800_000_000)

    func file(_ name: String, _ minutes: Double) -> StoredFile {
        StoredFile(path: name, modified: base.addingTimeInterval(minutes * 60))
    }

    @Test func syncAddsNewFilesAndDropsMissingOnes() {
        var index = HistoryIndex()
        #expect(index.sync([file("a.png", 0), file("b.png", 1)]) == ["a.png", "b.png"])
        index.setText("hello", for: "a.png")
        #expect(index.sync([file("a.png", 0), file("c.png", 2)]) == ["c.png"])
        #expect(index.names == ["c.png", "a.png"])
        #expect(index.text(for: "a.png") == "hello")
    }

    @Test func filesStillWaitingForTextAreReportedAgain() {
        var index = HistoryIndex()
        _ = index.sync([file("a.png", 0)])
        #expect(index.sync([file("a.png", 0)]) == ["a.png"])
        index.setText("", for: "a.png")
        #expect(index.sync([file("a.png", 0)]).isEmpty)
    }

    @Test func searchNeedsEveryKeywordAndIgnoresCase() {
        var index = HistoryIndex()
        _ = index.sync([file("a.png", 0), file("b.png", 1), file("c.png", 2)])
        index.setText("Deploy failed on Release Train", for: "a.png")
        index.setText("部署成功 release train", for: "b.png")
        index.setText("nothing", for: "c.png")
        #expect(index.search("release") == ["b.png", "a.png"])
        #expect(index.search("RELEASE failed") == ["a.png"])
        #expect(index.search("部署") == ["b.png"])
        #expect(index.search("  ") == ["c.png", "b.png", "a.png"])
    }

    @Test func theAppNameInFileNamesDoesNotMatchEverything() {
        var index = HistoryIndex()
        _ = index.sync([file("Pictor 2026-12-13 19.30.12.png", 0), file("Pictor 2026-12-13 19.31.00.png", 1)])
        index.setText("PICTOR TEST", for: "Pictor 2026-12-13 19.30.12.png")
        index.setText("", for: "Pictor 2026-12-13 19.31.00.png")
        #expect(index.search("pictor") == ["Pictor 2026-12-13 19.30.12.png"])
        // 日期仍然能搜。
        #expect(index.search("19.31") == ["Pictor 2026-12-13 19.31.00.png"])
    }

    @Test func savedIndexReadsBackTheSame() throws {
        var index = HistoryIndex()
        _ = index.sync([file("a.png", 0)])
        index.setText("abc", for: "a.png")
        let data = try JSONEncoder().encode(index)
        #expect(try JSONDecoder().decode(HistoryIndex.self, from: data) == index)
    }
}

struct LanguagePackProgressTests {
    @Test func installedPacksTranslateRightAway() {
        var progress = LanguagePackProgress(installed: true, now: 100)
        #expect(progress.stage == .translating)
        progress.update(installed: true, now: 105)
        #expect(progress.stage == .translating)
        progress.finish()
        #expect(progress.stage == .finished)
    }

    @Test func missingPacksCountSecondsUntilInstalled() {
        var progress = LanguagePackProgress(installed: false, now: 100)
        #expect(progress.stage == .downloading(seconds: 0))
        progress.update(installed: false, now: 112.7)
        #expect(progress.stage == .downloading(seconds: 12))
        progress.update(installed: false, now: 177)
        #expect(progress.stage == .downloading(seconds: 77))
        progress.update(installed: true, now: 178)
        #expect(progress.stage == .installedTranslating)
        progress.update(installed: true, now: 179)
        #expect(progress.stage == .installedTranslating)
        progress.finish()
        #expect(progress.stage == .finished)
    }

    @Test func translationCanFinishBeforeThePollNotices() {
        var progress = LanguagePackProgress(installed: false, now: 0)
        progress.finish()
        #expect(progress.stage == .finished)
        progress.update(installed: true, now: 3)
        #expect(progress.stage == .finished)
    }

    @Test func cancelledDownloadIsToldApartFromOtherFailures() {
        var cancelled = LanguagePackProgress(installed: false, now: 0)
        cancelled.fail(installed: false)
        #expect(cancelled.stage == .notDownloaded)

        var failed = LanguagePackProgress(installed: true, now: 0)
        failed.fail(installed: true)
        #expect(failed.stage == .failed)
        failed.update(installed: true, now: 9)
        #expect(failed.stage == .failed)
    }

    @Test func clockGoingBackwardsNeverShowsNegativeSeconds() {
        var progress = LanguagePackProgress(installed: false, now: 50)
        progress.update(installed: false, now: 40)
        #expect(progress.stage == .downloading(seconds: 0))
    }
}
