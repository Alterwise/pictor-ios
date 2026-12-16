import CoreGraphics
import Foundation

/// 二维码（条形码）里的内容：网址就能打开，别的都当文字。
public enum QRContent: Equatable, Sendable {
    case link(URL)
    case text(String)

    public static func classify(_ raw: String) -> QRContent {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://"), let url = URL(string: trimmed), url.host != nil {
            return .link(url)
        }
        if lower.hasPrefix("www."), !trimmed.contains(" "), let url = URL(string: "https://" + trimmed) {
            return .link(url)
        }
        return .text(trimmed)
    }
}

/// 识别出的一段文字和它的位置（左上原点）。
public struct TextFragment: Equatable, Sendable {
    public var text: String
    public var box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// 把识别出的片段按位置拼回一行一行的文字。
public enum TextLayout {
    public static func join(_ fragments: [TextFragment]) -> String {
        let sorted = fragments.filter { !$0.text.isEmpty }.sorted { $0.box.midY < $1.box.midY }
        var lines: [[TextFragment]] = []
        for fragment in sorted {
            if let last = lines.last, let reference = last.first,
               abs(fragment.box.midY - reference.box.midY) <= min(fragment.box.height, reference.box.height) / 2 {
                lines[lines.count - 1].append(fragment)
            } else {
                lines.append([fragment])
            }
        }
        return lines.map { line in
            let ordered = line.sorted { $0.box.minX < $1.box.minX }
            var text = ""
            for (index, fragment) in ordered.enumerated() {
                if index > 0 {
                    let previous = ordered[index - 1]
                    let gap = fragment.box.minX - previous.box.maxX
                    let cjk = isCJK(previous.text.last) && isCJK(fragment.text.first)
                    text += cjk && gap < previous.box.height ? "" : " "
                }
                text += fragment.text
            }
            return text
        }.joined(separator: "\n")
    }

    static func isCJK(_ character: Character?) -> Bool {
        guard let scalar = character?.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3000...0x303F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }
}

/// 翻译方向：原文主要是中文就译成英文，否则译成中文。
/// 一次翻译的原文语言和目标语言。
public struct TranslationPair: Equatable, Sendable {
    public var source: String
    public var target: String

    public init(source: String, target: String) {
        self.source = source
        self.target = target
    }
}

/// 只做中文和英文互译，系统只需要这两个语言包。
public enum TranslationDirection {
    public static let chinese = "zh-Hans"
    public static let english = "en"

    /// 设置和面板里能选的目标语言。
    public static func isSupportedTarget(_ language: String?) -> Bool {
        language == chinese || language == english
    }

    /// 原文主要是中文就译成英文，否则译成中文。原文语言也写死成中文或英文，
    /// 不交给系统自动判断：繁体按中文处理，法文等西文按英文处理，系统就不会提示下载别的语言包。
    /// 有日文假名、韩文，或者大部分是别的文字（俄文等），或者没有中英文字母，返回 nil，不翻译。
    /// target 是选定的目标语言，只认中文和英文，别的值当成自动。
    public static func pair(for text: String, target: String? = nil) -> TranslationPair? {
        var han = 0, latin = 0, other = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF:
                return nil
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF: han += 1
            case 0x41...0x5A, 0x61...0x7A: latin += 1
            default:
                if scalar.properties.isAlphabetic { other += 1 }
            }
        }
        guard han + latin > 0, other <= han + latin else { return nil }
        let goal: String
        if let target, isSupportedTarget(target) {
            goal = target
        } else {
            goal = han > 0 && han * 2 >= latin ? english : chinese
        }
        return TranslationPair(source: goal == english ? chinese : english, target: goal)
    }
}

/// 翻译时语言包处在哪一步，决定识别面板里显示哪条提示。
/// 系统不给下载百分比，只能轮询「装没装好」，所以下载中只显示已用秒数。时间用秒，方便测试。
public struct LanguagePackProgress: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        /// 语言包已装好，直接翻译。
        case translating
        /// 语言包没装：系统弹出下载窗口，等它下载，seconds 是已用秒数。
        case downloading(seconds: Int)
        /// 下载装好了，正在翻译。
        case installedTranslating
        case finished
        /// 翻译没成，语言包也还没装（多半是下载窗口点了取消）。
        case notDownloaded
        /// 语言包装好了，翻译本身失败。
        case failed
    }

    public private(set) var stage: Stage
    private let startedAt: Double

    public init(installed: Bool, now: Double) {
        startedAt = now
        stage = installed ? .translating : .downloading(seconds: 0)
    }

    /// 轮询时调用：installed 是这次查到的语言包状态。
    public mutating func update(installed: Bool, now: Double) {
        guard case .downloading = stage else { return }
        stage = installed ? .installedTranslating : .downloading(seconds: max(0, Int(now - startedAt)))
    }

    public mutating func finish() {
        stage = .finished
    }

    /// 翻译失败时调用：installed 是失败后再查一次的语言包状态。
    public mutating func fail(installed: Bool) {
        stage = installed ? .failed : .notDownloaded
    }
}

/// 8 位一个通道的颜色。
public struct RGB8: Equatable, Sendable {
    public var r: Int, g: Int, b: Int

    public init(r: Int, g: Int, b: Int) {
        self.r = r; self.g = g; self.b = b
    }
}

/// 取色复制的格式。rawValue 用来存设置。
public enum ColorFormat: String, CaseIterable, Codable, Sendable {
    case hex, rgb, hsl

    /// ⇧ + 单击复制的另一种格式。
    public var alternate: ColorFormat { self == .hex ? .rgb : .hex }

    public func string(_ c: RGB8) -> String {
        switch self {
        case .hex:
            return String(format: "#%02X%02X%02X", c.r, c.g, c.b)
        case .rgb:
            return "rgb(\(c.r), \(c.g), \(c.b))"
        case .hsl:
            let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
            let maxV = max(r, g, b), minV = min(r, g, b)
            let l = (maxV + minV) / 2
            let d = maxV - minV
            var h = 0.0, s = 0.0
            if d > 0 {
                s = d / (1 - abs(2 * l - 1))
                switch maxV {
                case r: h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6)
                case g: h = 60 * ((b - r) / d + 2)
                default: h = 60 * ((r - g) / d + 4)
                }
                if h < 0 { h += 360 }
            }
            return "hsl(\(Int(h.rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
        }
    }
}

/// 截图历史的文字索引：每个文件识别出的文字，用来按关键词搜。
public struct HistoryIndex: Codable, Equatable, Sendable {
    private struct Entry: Codable, Equatable, Sendable {
        var modified: Date
        /// nil 表示还没识别；空字符串表示识别过但图里没字。
        var text: String?
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    /// 和文件夹里现有的文件对齐：新文件加进来，不在了的去掉。返回还没识别文字的文件（按传进来的顺序）。
    public mutating func sync(_ files: [StoredFile]) -> [String] {
        let present = Set(files.map(\.path))
        entries = entries.filter { present.contains($0.key) }
        var pending: [String] = []
        for file in files {
            if var entry = entries[file.path] {
                if entry.modified != file.modified {
                    entry.modified = file.modified
                    entry.text = nil
                }
                entries[file.path] = entry
                if entry.text == nil { pending.append(file.path) }
            } else {
                entries[file.path] = Entry(modified: file.modified, text: nil)
                pending.append(file.path)
            }
        }
        return pending
    }

    public mutating func setText(_ text: String, for name: String) {
        entries[name]?.text = text
    }

    public func text(for name: String) -> String? {
        entries[name]?.text
    }

    /// 所有文件，新的在前。
    public var names: [String] {
        entries.sorted { $0.value.modified > $1.value.modified }.map(\.key)
    }

    /// 按关键词搜：每个词都要出现在识别出的文字或文件名里，不分大小写；新的在前。空关键词返回全部。
    /// 文件名开头的「Pictor 」不算，不然搜 pictor 会把所有文件都搜出来。
    public func search(_ query: String) -> [String] {
        let keywords = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !keywords.isEmpty else { return names }
        return names.filter { name in
            let shownName = name.hasPrefix("Pictor ") ? String(name.dropFirst("Pictor ".count)) : name
            let haystack = (entries[name]?.text ?? "") + "\n" + shownName
            return keywords.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}
