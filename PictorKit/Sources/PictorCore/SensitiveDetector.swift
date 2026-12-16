import Foundation

/// 自动打码能认出的敏感信息种类。rawValue 用来存设置，不要改。
public enum SensitiveKind: String, CaseIterable, Codable, Sendable {
    case email, phone, ipAddress, secret, idCard, bankCard

    /// 几种规则撞在同一段文字上时，排前面的优先。
    var priority: Int {
        switch self {
        case .secret: return 0
        case .email: return 1
        case .idCard: return 2
        case .bankCard: return 3
        case .phone: return 4
        case .ipAddress: return 5
        }
    }
}

/// 一处敏感信息：种类、原文、在原文里的位置（UTF-16 偏移，和 NSString、Vision 一致）。
public struct SensitiveMatch: Equatable, Sendable {
    public var kind: SensitiveKind
    public var text: String
    public var range: NSRange
}

/// 在识别出的文字里找邮箱、手机号、IP、密钥 token、身份证号、银行卡号。
public enum SensitiveDetector {
    /// NSRegularExpression 匹配是线程安全的，规则建好后不再改。
    private struct Rule: @unchecked Sendable {
        let kind: SensitiveKind
        let regex: NSRegularExpression
        let accept: @Sendable (String) -> Bool
    }

    private static func make(_ kind: SensitiveKind, _ pattern: String,
                             accept: @escaping @Sendable (String) -> Bool = { _ in true }) -> Rule {
        Rule(kind: kind, regex: try! NSRegularExpression(pattern: pattern), accept: accept)
    }

    private static let rules: [Rule] = [
        make(.email, #"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#),
        // 中国大陆手机号，可带 +86；前后不能连着别的数字。
        make(.phone, #"(?<![\d+])(?:\+?86[- ]?)?1[3-9]\d{9}(?!\d)"#),
        // 带 + 号的国际号码：国家码加两到四组数字。
        make(.phone, #"(?<![\d+])\+\d{1,3}(?:[- ]?\d{2,4}){2,4}(?!\d)"#) { $0.filter(\.isNumber).count >= 8 },
        make(.ipAddress, #"(?<![\d.])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?![\d.])"#),
        // IPv6：要么有「::」，要么正好 8 组，免得把 12:30:45 这种时间当成地址。
        make(.ipAddress, #"(?<![0-9A-Fa-f:])(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{1,4}(?![0-9A-Fa-f:])"#) {
            $0.contains("::") || $0.filter { $0 == ":" }.count == 7
        },
        // 常见云服务、代码托管、聊天工具的密钥前缀，和 JWT。
        make(.secret, #"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|glpat-[A-Za-z0-9_-]{20,}|xox[abprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35})"#),
        make(.secret, #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#),
        // 长串随机字符：32 位以上（末尾可带 base64 的 = 补位），大小写字母和数字都有（普通单词、下划线连起来的名字不算）。
        make(.secret, #"(?<![A-Za-z0-9+/_-])[A-Za-z0-9+/_-]{32,}={0,2}(?![A-Za-z0-9+/_=-])"#) { token in
            token.contains(where: \.isNumber) && token.contains(where: \.isUppercase) && token.contains(where: \.isLowercase)
        },
        make(.idCard, #"(?<!\d)\d{17}[\dXx](?!\d)"#, accept: validIDCard),
        make(.bankCard, #"(?<!\d)\d(?:[ -]?\d){12,18}(?!\d)"#) { passesLuhn($0.filter(\.isNumber)) },
    ]

    public static func matches(in text: String, kinds: Set<SensitiveKind> = Set(SensitiveKind.allCases)) -> [SensitiveMatch] {
        let ns = text as NSString
        var candidates: [SensitiveMatch] = []
        for rule in rules where kinds.contains(rule.kind) {
            for result in rule.regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let found = ns.substring(with: result.range)
                if rule.accept(found) { candidates.append(SensitiveMatch(kind: rule.kind, text: found, range: result.range)) }
            }
        }
        // 撞在一起时：种类优先级高的先占，同级的长的先占。
        candidates.sort { a, b in
            a.kind.priority != b.kind.priority ? a.kind.priority < b.kind.priority : a.range.length > b.range.length
        }
        var accepted: [SensitiveMatch] = []
        for candidate in candidates where !accepted.contains(where: { NSIntersectionRange($0.range, candidate.range).length > 0 }) {
            accepted.append(candidate)
        }
        return accepted.sorted { $0.range.location < $1.range.location }
    }

    /// 18 位身份证号的校验位（GB 11643）。
    static func validIDCard(_ id: String) -> Bool {
        let chars = Array(id.uppercased())
        guard chars.count == 18 else { return false }
        let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
        var sum = 0
        for i in 0..<17 {
            guard let digit = chars[i].wholeNumberValue else { return false }
            sum += digit * weights[i]
        }
        let check = Array("10X98765432")[sum % 11]
        return chars[17] == check
    }

    /// Luhn 校验（银行卡号）。
    static func passesLuhn(_ digits: String) -> Bool {
        let values = digits.compactMap(\.wholeNumberValue)
        guard (13...19).contains(values.count) else { return false }
        var sum = 0
        for (index, value) in values.reversed().enumerated() {
            if index % 2 == 1 {
                let doubled = value * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += value
            }
        }
        return sum % 10 == 0
    }
}
