import Foundation
import Testing
@testable import PictorCore

/// 快捷键设置：18 个默认键、撞键、系统保留键、清空、恢复默认、保存读取、显示文字、分期注册。
struct ShortcutTests {
    typealias K = VirtualKey
    let ctrl: KeyModifiers = [.control]
    let ctrlShift: KeyModifiers = [.control, .shift]

    @Test func eighteenDefaultsMatchTheSpecTable() {
        let map = ShortcutMap.defaults
        let expected: [HotkeyAction: KeyCombo] = [
            .areaCapture: KeyCombo(keyCode: K.a, modifiers: ctrl),
            .windowCapture: KeyCombo(keyCode: K.z, modifiers: ctrl),
            .lastRegionCapture: KeyCombo(keyCode: K.x, modifiers: ctrl),
            .presetCapture: KeyCombo(keyCode: K.g, modifiers: ctrl),
            .quickCapture: KeyCombo(keyCode: K.q, modifiers: ctrl),
            .frameCapture: KeyCombo(keyCode: K.r, modifiers: ctrl),
            .delayedCapture: KeyCombo(keyCode: K.d, modifiers: ctrl),
            .scrollCapture: KeyCombo(keyCode: K.l, modifiers: ctrlShift),
            .colorPicker: KeyCombo(keyCode: K.c, modifiers: ctrlShift),
            .recordScreen: KeyCombo(keyCode: K.w, modifiers: ctrl),
            .pauseRecording: KeyCombo(keyCode: K.p, modifiers: ctrl),
            .recordAudio: KeyCombo(keyCode: K.e, modifiers: ctrl),
            .recognizeText: KeyCombo(keyCode: K.o, modifiers: ctrl),
            .translate: KeyCombo(keyCode: K.t, modifiers: ctrl),
            .pinClipboard: KeyCombo(keyCode: K.s, modifiers: ctrl),
            .togglePins: KeyCombo(keyCode: K.h, modifiers: ctrl),
            .history: KeyCombo(keyCode: K.f, modifiers: ctrl),
            .screenAnnotate: KeyCombo(keyCode: K.b, modifiers: ctrl),
        ]
        #expect(HotkeyAction.allCases.count == 18)
        #expect(map.bindings == expected)
    }

    @Test func assigningAComboUsedByAnotherActionIsRefused() {
        var map = ShortcutMap.defaults
        let result = map.assign(KeyCombo(keyCode: K.a, modifiers: ctrl), to: .history)
        #expect(result == .conflict(.areaCapture))
        #expect(map[.history] == KeyCombo(keyCode: K.f, modifiers: ctrl))
    }

    @Test func reassigningTheSameComboToItselfIsFine() {
        var map = ShortcutMap.defaults
        #expect(map.assign(KeyCombo(keyCode: K.a, modifiers: ctrl), to: .areaCapture) == .assigned)
    }

    @Test func systemShortcutsAreReserved() {
        var map = ShortcutMap.defaults
        #expect(map.assign(KeyCombo(keyCode: K.space, modifiers: ctrl), to: .history) == .reserved(.inputSource))
        #expect(map.assign(KeyCombo(keyCode: K.space, modifiers: [.control, .option]), to: .history) == .reserved(.inputSource))
        #expect(map.assign(KeyCombo(keyCode: K.space, modifiers: [.command]), to: .history) == .reserved(.spotlight))
        #expect(map.assign(KeyCombo(keyCode: K.space, modifiers: [.option, .command]), to: .history) == .reserved(.spotlight))
        #expect(map.assign(KeyCombo(keyCode: K.four, modifiers: [.command, .shift]), to: .history) == .reserved(.systemScreenshot))
        #expect(map.assign(KeyCombo(keyCode: K.three, modifiers: [.control, .command, .shift]), to: .history) == .reserved(.systemScreenshot))
        #expect(map.assign(KeyCombo(keyCode: K.five, modifiers: [.command, .shift]), to: .history) == .reserved(.systemScreenshot))
        #expect(map[.history] == KeyCombo(keyCode: K.f, modifiers: ctrl))
    }

    @Test func commandOnlyCombosBelongToAppsAndAreRefused() {
        var map = ShortcutMap.defaults
        #expect(map.assign(KeyCombo(keyCode: K.q, modifiers: [.command]), to: .history) == .reserved(.appEditing))
        #expect(map.assign(KeyCombo(keyCode: K.c, modifiers: [.command]), to: .history) == .reserved(.appEditing))
    }

    @Test func clearRemovesTheBindingAndResetRestoresDefaults() {
        var map = ShortcutMap.defaults
        map.clear(.areaCapture)
        #expect(map[.areaCapture] == nil)
        #expect(map.assign(KeyCombo(keyCode: K.a, modifiers: ctrl), to: .history) == .assigned)
        map.resetToDefaults()
        #expect(map == .defaults)
    }

    @Test func savedMapReadsBackTheSame() {
        let store = MemoryStore()
        var map = ShortcutMap.defaults
        map.clear(.translate)
        _ = map.assign(KeyCombo(keyCode: K.y, modifiers: [.control, .option]), to: .history)
        ShortcutStorage.save(map, to: store)
        #expect(ShortcutStorage.load(from: store) == map)
    }

    @Test func missingOrBrokenStorageFallsBackToDefaults() {
        let store = MemoryStore()
        #expect(ShortcutStorage.load(from: store) == .defaults)
        store.values[ShortcutStorage.key] = Data("not json".utf8)
        #expect(ShortcutStorage.load(from: store) == .defaults)
    }

    @Test func unknownActionNamesInStorageAreSkipped() throws {
        let json = #"{"areaCapture":{"keyCode":0,"modifiers":1},"futureThing":{"keyCode":1,"modifiers":1}}"#
        let map = try JSONDecoder().decode(ShortcutMap.self, from: Data(json.utf8))
        #expect(map.bindings == [.areaCapture: KeyCombo(keyCode: K.a, modifiers: ctrl)])
    }

    @Test func comboTextUsesMacSymbols() {
        #expect(KeyComboFormatter.string(for: KeyCombo(keyCode: K.l, modifiers: ctrlShift)) == "⌃⇧L")
        #expect(KeyComboFormatter.string(for: KeyCombo(keyCode: K.a, modifiers: ctrl)) == "⌃A")
        #expect(KeyComboFormatter.string(for: KeyCombo(keyCode: K.returnKey, modifiers: [.option, .command])) == "⌥⌘↩")
    }

    @Test func onlyActionsOfDeliveredPhasesAreRegistered() {
        let phase1 = ShortcutMap.defaults.activeBindings(upToPhase: 1)
        #expect(Set(phase1.keys) == [.areaCapture, .windowCapture, .lastRegionCapture, .presetCapture,
                                      .quickCapture, .pinClipboard, .togglePins])
        let phase2 = ShortcutMap.defaults.activeBindings(upToPhase: 2)
        #expect(phase2.count == 12)
        #expect(phase2[.recognizeText] != nil && phase2[.history] != nil && phase2[.colorPicker] != nil)
        #expect(ShortcutMap.defaults.activeBindings(upToPhase: 4).count == 18)
    }
}

final class MemoryStore: KeyValueStore {
    var values: [String: Any] = [:]
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
