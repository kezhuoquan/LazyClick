import Foundation

// MARK: - Inputs

public enum TouchGestureKind: String, Codable, CaseIterable, Sendable, Hashable {
    case move
    case singleTap
    case doubleTap
    case doubleTapHoldMove
}

public struct ButtonTrigger: Equatable, Hashable, Codable, Sendable {
    public var control: RemoteControl
    public var modifier: RemoteControl?

    public init(control: RemoteControl, modifier: RemoteControl? = nil) {
        self.control = control
        self.modifier = modifier
    }
}

public struct TouchTrigger: Equatable, Hashable, Codable, Sendable {
    public var gesture: TouchGestureKind
    public var modifier: RemoteControl?

    public init(gesture: TouchGestureKind, modifier: RemoteControl? = nil) {
        self.gesture = gesture
        self.modifier = modifier
    }
}

/// A persistable input identity. Recognition phases and continuous gesture values
/// live in events, not in this key, so the same mapping model works for taps and holds.
public enum InputTrigger: Equatable, Hashable, Sendable {
    case button(ButtonTrigger)
    case touch(TouchTrigger)

    public static func button(_ control: RemoteControl, modifier: RemoteControl? = nil) -> Self {
        .button(ButtonTrigger(control: control, modifier: modifier))
    }

    public static func touch(_ gesture: TouchGestureKind, modifier: RemoteControl? = nil) -> Self {
        .touch(TouchTrigger(gesture: gesture, modifier: modifier))
    }

    public var id: String {
        switch self {
        case .button(let button):
            if let modifier = button.modifier {
                return "button:\(modifier.rawValue)+\(button.control.rawValue)"
            }
            return "button:\(button.control.rawValue)"
        case .touch(let touch):
            if let modifier = touch.modifier {
                return "touch:\(touch.gesture.rawValue):\(modifier.rawValue)"
            }
            return "touch:\(touch.gesture.rawValue)"
        }
    }
}

extension InputTrigger: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let id = try container.decode(String.self)
        let parts = id.split(separator: ":").map(String.init)
        guard let kind = parts.first else { throw Self.invalidID(id) }
        switch kind {
        case "button" where parts.count == 2:
            let controls = parts[1].split(separator: "+").map(String.init)
            if controls.count == 1, let control = RemoteControl(rawValue: controls[0]) {
                self = .button(control)
            } else if controls.count == 2,
                let modifier = RemoteControl(rawValue: controls[0]),
                let control = RemoteControl(rawValue: controls[1]),
                modifier != control
            {
                self = .button(control, modifier: modifier)
            } else {
                throw Self.invalidID(id)
            }
        case "touch" where parts.count == 2 || parts.count == 3:
            guard let gesture = TouchGestureKind(rawValue: parts[1]) else { throw Self.invalidID(id) }
            let modifier = parts.count == 3 ? RemoteControl(rawValue: parts[2]) : nil
            if parts.count == 3, modifier == nil { throw Self.invalidID(id) }
            self = .touch(gesture, modifier: modifier)
        default:
            throw Self.invalidID(id)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }

    private static func invalidID(_ id: String) -> DecodingError {
        .dataCorrupted(.init(codingPath: [], debugDescription: "Invalid input trigger: \(id)"))
    }
}

public struct RecognizedInput: Equatable, Sendable {
    public var trigger: InputTrigger
    public var phase: InputPhase

    public init(trigger: InputTrigger, phase: InputPhase) {
        self.trigger = trigger
        self.phase = phase
    }
}

// MARK: - Actions

public enum MouseAction: String, Codable, CaseIterable, Sendable, Hashable {
    case leftClick
    case rightClick
    case middleClick
    case doubleClick
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight

    public var repeatsWhileHeld: Bool {
        switch self {
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight: true
        default: false
        }
    }
}

public enum MediaAction: String, Codable, CaseIterable, Sendable, Hashable {
    case playPause
    case nextTrack
    case previousTrack
    case mute
    case volumeUp
    case volumeDown
    case brightnessUp
    case brightnessDown

    public var repeatsWhileHeld: Bool {
        switch self {
        case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown: true
        default: false
        }
    }
}

public enum SurfaceAction: String, Codable, Sendable, Hashable {
    case move
    case scroll
    case drag
}

public struct KeyboardModifiers: OptionSet, Codable, Sendable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let command = Self(rawValue: 1 << 0)
    public static let control = Self(rawValue: 1 << 1)
    public static let option = Self(rawValue: 1 << 2)
    public static let shift = Self(rawValue: 1 << 3)
}

public struct KeyboardShortcut: Equatable, Hashable, Codable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyboardModifiers

    public init(keyCode: UInt16, modifiers: KeyboardModifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let returnKey = Self(keyCode: 36)
    public static let escape = Self(keyCode: 53)
    public static let delete = Self(keyCode: 51)
    public static let leftArrow = Self(keyCode: 123)
    public static let rightArrow = Self(keyCode: 124)
    public static let downArrow = Self(keyCode: 125)
    public static let upArrow = Self(keyCode: 126)
}

public enum MappingAction: Equatable, Hashable, Codable, Sendable {
    case mouse(MouseAction)
    case shortcut(KeyboardShortcut)
    case repeatingShortcut(KeyboardShortcut)
    case media(MediaAction)
    case voiceInput
    /// Fixed touch mappings use these continuous actions. Button editors filter them out.
    case surface(SurfaceAction)
}

// MARK: - Profiles

public struct MappingTable: Equatable, Sendable {
    public private(set) var assignments: [InputTrigger: MappingAction]

    public init(assignments: [InputTrigger: MappingAction] = [:]) {
        self.assignments = assignments
    }

    public func action(for trigger: InputTrigger) -> MappingAction? {
        assignments[trigger]
    }

    public mutating func bind(_ trigger: InputTrigger, to action: MappingAction) {
        assignments[trigger] = action
    }

    public mutating func unbind(_ trigger: InputTrigger) {
        assignments.removeValue(forKey: trigger)
    }

    public mutating func removeAll() {
        assignments.removeAll()
    }
}

extension MappingTable: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode([String: MappingAction].self)
        var decoded: [InputTrigger: MappingAction] = [:]
        for (key, action) in raw {
            let trigger = try InputTrigger.from(id: key)
            decoded[trigger] = action
        }
        self.init(assignments: decoded)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        let raw = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.id, $0.value) })
        try container.encode(raw)
    }
}

public enum MappingEntry: Equatable, Hashable, Codable, Sendable {
    /// Explicitly suppress the global action. An absent entry means inherit.
    case disabled
    case action(MappingAction)
}

public struct ApplicationMapping: Equatable, Sendable {
    public var displayName: String
    public private(set) var overrides: [InputTrigger: MappingEntry]

    public init(displayName: String, overrides: [InputTrigger: MappingEntry] = [:]) {
        self.displayName = displayName
        self.overrides = overrides
    }

    public func entry(for trigger: InputTrigger) -> MappingEntry? {
        overrides[trigger]
    }

    public mutating func setEntry(_ entry: MappingEntry?, for trigger: InputTrigger) {
        overrides[trigger] = entry
    }

    public mutating func removeAll() {
        overrides.removeAll()
    }
}

extension ApplicationMapping: Codable {
    private enum CodingKeys: String, CodingKey { case displayName, overrides }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try container.decode(String.self, forKey: .displayName)
        let raw = try container.decodeIfPresent([String: MappingEntry].self, forKey: .overrides) ?? [:]
        var decoded: [InputTrigger: MappingEntry] = [:]
        for (key, entry) in raw {
            decoded[try InputTrigger.from(id: key)] = entry
        }
        overrides = decoded
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(displayName, forKey: .displayName)
        let raw = Dictionary(uniqueKeysWithValues: overrides.map { ($0.key.id, $0.value) })
        try container.encode(raw, forKey: .overrides)
    }
}

public struct ControlMapping: Equatable, Codable, Sendable {
    public var global: MappingTable
    public var applications: [String: ApplicationMapping]
    public var modifier: RemoteControl?

    public init(
        global: MappingTable,
        applications: [String: ApplicationMapping] = [:],
        modifier: RemoteControl? = .mute
    ) {
        self.global = global
        self.applications = applications
        self.modifier = modifier
    }

    public static let recommended = ControlMapping(global: .recommended, modifier: .mute)
}

public struct InputContext: Equatable, Sendable {
    public var applicationBundleID: String?
    public var textInputActive: Bool

    public init(applicationBundleID: String? = nil, textInputActive: Bool = false) {
        self.applicationBundleID = applicationBundleID
        self.textInputActive = textInputActive
    }
}

public enum MappingResolution: Equatable, Sendable {
    case unhandled
    case disabled
    case action(MappingAction)
}

/// Pure mapping policy. It does not inspect AppKit or perform events, which keeps
/// global, text-input and per-app precedence testable in the core package.
public struct MappingResolver: Sendable {
    public var mapping: ControlMapping

    public init(mapping: ControlMapping) {
        self.mapping = mapping
    }

    public func resolve(_ trigger: InputTrigger, context: InputContext = InputContext()) -> MappingResolution {
        switch trigger {
        case .touch(let touch):
            return resolveTouch(touch)
        case .button(let button):
            if context.textInputActive, button.modifier == nil,
                let fixed = Self.textInputAction(for: button.control)
            {
                return .action(fixed)
            }
            if let bundleID = context.applicationBundleID,
                let entry = mapping.applications[bundleID]?.entry(for: trigger)
            {
                switch entry {
                case .disabled: return .disabled
                case .action(let action): return .action(action)
                }
            }
            if let action = mapping.global.action(for: trigger) { return .action(action) }
            return .unhandled
        }
    }

    private func resolveTouch(_ touch: TouchTrigger) -> MappingResolution {
        if touch.modifier == nil {
            switch touch.gesture {
            case .move: return .action(.surface(.move))
            case .singleTap: return .action(.mouse(.leftClick))
            case .doubleTap: return .action(.mouse(.doubleClick))
            case .doubleTapHoldMove: return .action(.surface(.scroll))
            }
        }
        if touch.gesture == .move, touch.modifier != nil, touch.modifier == mapping.modifier {
            return .action(.surface(.drag))
        }
        return .unhandled
    }

    private static func textInputAction(for control: RemoteControl) -> MappingAction? {
        switch control {
        case .ringLeft: .repeatingShortcut(.leftArrow)
        case .ringRight: .repeatingShortcut(.rightArrow)
        case .ringDown: .repeatingShortcut(.downArrow)
        case .ringUp: .repeatingShortcut(.upArrow)
        case .center: .repeatingShortcut(.returnKey)
        case .back: .repeatingShortcut(.delete)
        default: nil
        }
    }
}

extension InputTrigger {
    fileprivate static func from(id: String) throws -> Self {
        let data = Data("\"\(id)\"".utf8)
        do {
            return try JSONDecoder().decode(Self.self, from: data)
        } catch {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "Invalid input trigger: \(id)")
            )
        }
    }
}

// MARK: - Recommended mappings

extension MappingTable {
    public static let recommended = MappingTable(assignments: [
        .button(.ringUp): .repeatingShortcut(.upArrow),
        .button(.ringLeft): .repeatingShortcut(.leftArrow),
        .button(.center): .shortcut(.returnKey),
        .button(.ringRight): .repeatingShortcut(.rightArrow),
        .button(.ringDown): .repeatingShortcut(.downArrow),
        .button(.siri): .voiceInput,
        .button(.back): .shortcut(.escape),
        .button(.tv): .shortcut(KeyboardShortcut(keyCode: 126, modifiers: [.control])),
        .button(.playPause): .media(.playPause),
        .button(.mute): .media(.mute),
        .button(.volumeUp): .media(.volumeUp),
        .button(.volumeDown): .media(.volumeDown),
        .button(.ringUp, modifier: .mute): .repeatingShortcut(
            KeyboardShortcut(keyCode: 126, modifiers: [.shift])),
        .button(.ringLeft, modifier: .mute): .repeatingShortcut(
            KeyboardShortcut(keyCode: 123, modifiers: [.shift])),
        .button(.center, modifier: .mute): .mouse(.rightClick),
        .button(.ringRight, modifier: .mute): .repeatingShortcut(
            KeyboardShortcut(keyCode: 124, modifiers: [.shift])),
        .button(.ringDown, modifier: .mute): .repeatingShortcut(
            KeyboardShortcut(keyCode: 125, modifiers: [.shift])),
        .button(.tv, modifier: .mute): .shortcut(KeyboardShortcut(keyCode: 48, modifiers: [.command])),
        .button(.playPause, modifier: .mute): .media(.nextTrack),
        .button(.volumeUp, modifier: .mute): .media(.brightnessUp),
        .button(.volumeDown, modifier: .mute): .media(.brightnessDown),
    ])
}
