/// 18 个能设全局快捷键的功能。rawValue 用来存设置，不要改。
public enum HotkeyAction: String, CaseIterable, Codable, Sendable {
    case areaCapture
    case windowCapture
    case lastRegionCapture
    case presetCapture
    case quickCapture
    case frameCapture
    case delayedCapture
    case scrollCapture
    case colorPicker
    case recordScreen
    case pauseRecording
    case recordAudio
    case recognizeText
    case translate
    case pinClipboard
    case togglePins
    case history
    case screenAnnotate

    /// 在第几期交付。还没交付的功能不注册快捷键，免得白占别的 App 的键。
    public var phase: Int {
        switch self {
        case .areaCapture, .windowCapture, .lastRegionCapture, .presetCapture, .quickCapture,
             .pinClipboard, .togglePins:
            return 1
        case .recognizeText, .translate, .colorPicker, .delayedCapture, .history:
            return 2
        case .recordScreen, .pauseRecording, .recordAudio, .screenAnnotate:
            return 3
        case .scrollCapture, .frameCapture:
            return 4
        }
    }
}
