import Foundation
import LazyClickCore

struct SettingsDocument: Codable, Equatable {
    var map: BindingMap
    var pointerSpeed: Double

    static let recommended = SettingsDocument(
        map: .recommended,
        pointerSpeed: PointerTuning.standard.speed
    )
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
