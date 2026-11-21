import Foundation
import LazyClickCore

struct SettingsDocument: Codable, Equatable {
    var map: BindingMap
    var pointerSpeed: Double
    /// Independent of pointer speed. Missing from older files uses the pointer default.
    var dragSensitivity: Double
    /// Held while sliding to drag. Missing from older files, so those keep the center button.
    var dragModifier: RemoteControl?

    static let recommended = SettingsDocument(
        map: .recommended,
        pointerSpeed: PointerTuning.standard.speed,
        dragSensitivity: PointerTuning.standard.speed,
        dragModifier: .center
    )

    init(map: BindingMap, pointerSpeed: Double, dragSensitivity: Double, dragModifier: RemoteControl?) {
        self.map = map
        self.pointerSpeed = pointerSpeed
        self.dragSensitivity = dragSensitivity
        self.dragModifier = dragModifier
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        map = try container.decode(BindingMap.self, forKey: .map)
        pointerSpeed = try container.decode(Double.self, forKey: .pointerSpeed)
        dragSensitivity = try container.decodeIfPresent(Double.self, forKey: .dragSensitivity)
            ?? PointerTuning.standard.speed
        if container.contains(.dragModifier) {
            let raw = try container.decodeIfPresent(String.self, forKey: .dragModifier)
            dragModifier = raw.flatMap(RemoteControl.init(rawValue:))
        } else {
            dragModifier = .center
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(map, forKey: .map)
        try container.encode(pointerSpeed, forKey: .pointerSpeed)
        try container.encode(dragSensitivity, forKey: .dragSensitivity)
        try container.encode(dragModifier, forKey: .dragModifier)
    }

    private enum CodingKeys: String, CodingKey {
        case map
        case pointerSpeed
        case dragSensitivity
        case dragModifier
    }
}

@MainActor
final class MappingStore {
    private let url: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        url = base.appendingPathComponent("LazyClick/settings.json")
    }

    func load() -> SettingsDocument {
        guard let data = try? Data(contentsOf: url) else { return .recommended }
        return (try? JSONDecoder().decode(SettingsDocument.self, from: data)) ?? .recommended
    }

    func save(_ document: SettingsDocument) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(document).write(to: url, options: .atomic)
        } catch {
            // A failed save must not interrupt input. The next edit tries again.
        }
    }
}
