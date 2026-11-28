import Foundation
import LazyClickCore

struct SettingsDocument: Codable, Equatable {
    static let currentVersion = 2

    var version: Int
    var mapping: ControlMapping
    var pointerSpeed: Double
    var dragSensitivity: Double
    var isEnabled: Bool

    static let recommended = SettingsDocument(
        mapping: .recommended,
        pointerSpeed: PointerTuning.standard.speed,
        dragSensitivity: PointerTuning.standard.speed,
        isEnabled: true
    )

    init(
        mapping: ControlMapping,
        pointerSpeed: Double,
        dragSensitivity: Double,
        isEnabled: Bool = true,
        version: Int = SettingsDocument.currentVersion
    ) {
        self.version = version
        self.mapping = mapping
        self.pointerSpeed = pointerSpeed
        self.dragSensitivity = dragSensitivity
        self.isEnabled = isEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pointerSpeed =
            try container.decodeIfPresent(Double.self, forKey: .pointerSpeed)
            ?? PointerTuning.standard.speed
        dragSensitivity =
            try container.decodeIfPresent(Double.self, forKey: .dragSensitivity)
            ?? PointerTuning.standard.speed
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true

        if container.contains(.mapping) {
            version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
            mapping = try container.decode(ControlMapping.self, forKey: .mapping)
            return
        }

        // Version 1 stored one RemoteControl -> FunctionID table. Keep those custom
        // assignments while filling newly available controls with the recommended set.
        version = Self.currentVersion
        let legacyMap = try container.decodeIfPresent(BindingMap.self, forKey: .map) ?? .recommended
        var global = MappingTable.recommended
        for (control, function) in legacyMap.assignments {
            let action: MappingAction =
                switch function {
                case .voiceInput: .voiceInput
                case .leftClick: .mouse(.leftClick)
                case .rightClick: .mouse(.rightClick)
                }
            global.bind(.button(control), to: action)
        }
        let oldModifier: RemoteControl?
        if container.contains(.dragModifier) {
            let raw = try container.decodeIfPresent(String.self, forKey: .dragModifier)
            oldModifier = raw.flatMap(RemoteControl.init(rawValue:))
        } else {
            oldModifier = .center
        }
        // The old default was center. Preserve an explicitly different choice, but
        // move default installations to the new mute-key chord model.
        let modifier = oldModifier == .center ? RemoteControl.mute : oldModifier
        mapping = ControlMapping(global: global, modifier: modifier)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(mapping, forKey: .mapping)
        try container.encode(pointerSpeed, forKey: .pointerSpeed)
        try container.encode(dragSensitivity, forKey: .dragSensitivity)
        try container.encode(isEnabled, forKey: .isEnabled)
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case mapping
        case pointerSpeed
        case dragSensitivity
        case isEnabled
        case map
        case dragModifier
    }
}

@MainActor
final class MappingStore {
    private let url: URL

    init() {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(filePath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        url = base.appendingPathComponent("LazyClick/settings.json")
    }

    func load() -> SettingsDocument {
        guard let data = try? Data(contentsOf: url) else { return .recommended }
        return (try? JSONDecoder().decode(SettingsDocument.self, from: data)) ?? .recommended
    }

    func save(_ document: SettingsDocument) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(document).write(to: url, options: .atomic)
        } catch {
            // A failed save must not interrupt input. The next edit tries again.
        }
    }
}
