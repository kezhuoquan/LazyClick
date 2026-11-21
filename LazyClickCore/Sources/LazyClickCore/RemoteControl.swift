public enum RemoteControl: String, Codable, CaseIterable, Sendable, Hashable {
    case power
    case ringUp
    case ringLeft
    case center
    case ringRight
    case ringDown
    case siri
    case back
    case tv
    case playPause
    case mute
    case volumeUp
    case volumeDown

    /// Top-to-bottom order used by the settings rail.
    public static let railOrder: [RemoteControl] = allCases

    /// Direction ring. While the drag modifier is held, these extend a text selection.
    public var nudgesSelection: Bool {
        switch self {
        case .ringUp, .ringDown, .ringLeft, .ringRight: true
        default: false
        }
    }
}

public enum InputPhase: String, Codable, Sendable, Hashable {
    case began
    case ended
}

public struct RemoteEvent: Equatable, Sendable {
    public var control: RemoteControl
    public var phase: InputPhase

    public init(control: RemoteControl, phase: InputPhase) {
        self.control = control
        self.phase = phase
    }
}
