import Foundation

/// 系统或各 App 已经在用、不允许设给 Pictor 的组合键。
public enum ReservedShortcut: Equatable, Sendable {
    /// ⌃空格、⌃⌥空格：切换输入法。
    case inputSource
    /// ⌘空格、⌥⌘空格：Spotlight。
    case spotlight
    /// ⌘⇧3/4/5、⌃⌘⇧3/4：系统自带截图。
    case systemScreenshot
    /// 只带 ⌘ 的组合（⌘C、⌘Q……）：各 App 自己的常用键。
    case appEditing

    static func check(_ combo: KeyCombo) -> ReservedShortcut? {
        typealias K = VirtualKey
        let m = combo.modifiers
        if combo.keyCode == K.space {
            if m == [.control] || m == [.control, .option] { return .inputSource }
            if m == [.command] || m == [.option, .command] { return .spotlight }
        }
        if [K.three, K.four, K.five].contains(combo.keyCode),
           m == [.command, .shift] || m == [.control, .command, .shift] {
            return .systemScreenshot
        }
        if m == [.command] { return .appEditing }
        return nil
    }
}

/// 给某个功能设快捷键的结果。
public enum ShortcutAssignment: Equatable, Sendable {
    case assigned
    /// 这个组合键已经被另一个功能占了，没有设上。
    case conflict(HotkeyAction)
    /// 系统或各 App 在用，没有设上。
    case reserved(ReservedShortcut)
}

/// 18 个功能各自的快捷键。没有键的功能只能从菜单栏触发。
public struct ShortcutMap: Codable, Equatable, Sendable {
    public private(set) var bindings: [HotkeyAction: KeyCombo]

    public init(bindings: [HotkeyAction: KeyCombo]) {
        self.bindings = bindings
    }

    /// 存成以功能名为键的 JSON 对象；认不出的功能名（比如以后的版本加的）跳过。
    public init(from decoder: Decoder) throws {
        let raw = try [String: KeyCombo](from: decoder)
        var bindings: [HotkeyAction: KeyCombo] = [:]
        for (name, combo) in raw {
            if let action = HotkeyAction(rawValue: name) { bindings[action] = combo }
        }
        self.bindings = bindings
    }

    public func encode(to encoder: Encoder) throws {
        let raw = Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.rawValue, $0.value) })
        try raw.encode(to: encoder)
    }

    /// 出厂默认：沿用原来那款截图 App 的 ⌃ + 字母，新加的长截图、取色用 ⌃⇧。
    public static var defaults: ShortcutMap {
        typealias K = VirtualKey
        let ctrl: KeyModifiers = [.control]
        let ctrlShift: KeyModifiers = [.control, .shift]
        func key(_ code: UInt16, _ modifiers: KeyModifiers) -> KeyCombo { KeyCombo(keyCode: code, modifiers: modifiers) }
        return ShortcutMap(bindings: [
            .areaCapture: key(K.a, ctrl), .windowCapture: key(K.z, ctrl), .lastRegionCapture: key(K.x, ctrl),
            .presetCapture: key(K.g, ctrl), .quickCapture: key(K.q, ctrl), .frameCapture: key(K.r, ctrl),
            .delayedCapture: key(K.d, ctrl), .scrollCapture: key(K.l, ctrlShift), .colorPicker: key(K.c, ctrlShift),
            .recordScreen: key(K.w, ctrl), .pauseRecording: key(K.p, ctrl), .recordAudio: key(K.e, ctrl),
            .recognizeText: key(K.o, ctrl), .translate: key(K.t, ctrl), .pinClipboard: key(K.s, ctrl),
            .togglePins: key(K.h, ctrl), .history: key(K.f, ctrl), .screenAnnotate: key(K.b, ctrl),
        ])
    }

    public subscript(action: HotkeyAction) -> KeyCombo? { bindings[action] }

    public mutating func assign(_ combo: KeyCombo, to action: HotkeyAction) -> ShortcutAssignment {
        if let reserved = ReservedShortcut.check(combo) { return .reserved(reserved) }
        if let owner = bindings.first(where: { $0.value == combo && $0.key != action })?.key {
            return .conflict(owner)
        }
        bindings[action] = combo
        return .assigned
    }

    public mutating func clear(_ action: HotkeyAction) {
        bindings[action] = nil
    }

    public mutating func resetToDefaults() {
        self = .defaults
    }

    /// 要注册成全局快捷键的：只算已经交付（phase ≤ upToPhase）的功能。
    public func activeBindings(upToPhase phase: Int) -> [HotkeyAction: KeyCombo] {
        bindings.filter { $0.key.phase <= phase }
    }
}

/// 存设置的地方。App 里用 UserDefaults，测试里用内存替身。
public protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: KeyValueStore {}

/// 快捷键的保存和读取。
public enum ShortcutStorage {
    public static let key = "shortcuts.v1"

    public static func load(from store: KeyValueStore) -> ShortcutMap {
        guard let data = store.data(forKey: key),
              let map = try? JSONDecoder().decode(ShortcutMap.self, from: data) else { return .defaults }
        return map
    }

    public static func save(_ map: ShortcutMap, to store: KeyValueStore) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        store.set(data, forKey: key)
    }
}
