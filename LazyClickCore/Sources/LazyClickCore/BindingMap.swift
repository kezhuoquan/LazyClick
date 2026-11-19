public struct BindingMap: Equatable, Sendable {
    public private(set) var assignments: [RemoteControl: FunctionID]

    public init(assignments: [RemoteControl: FunctionID] = [:]) {
        self.assignments = assignments
    }

    public static let recommended = BindingMap(assignments: [.siri: .voiceInput])

    public func function(for control: RemoteControl) -> FunctionID? {
        assignments[control]
    }

    public func controls(boundTo function: FunctionID) -> [RemoteControl] {
        assignments
            .compactMap { $0.value == function ? $0.key : nil }
            .sorted { $0.rawValue < $1.rawValue }
    }

    public mutating func bind(_ control: RemoteControl, to function: FunctionID) {
        assignments[control] = function
    }

    public mutating func unbind(_ control: RemoteControl) {
        assignments.removeValue(forKey: control)
    }

    public mutating func removeAll() {
        assignments.removeAll()
    }
}

extension BindingMap: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode([String: String].self)
        var assignments: [RemoteControl: FunctionID] = [:]
        for (key, value) in raw {
            guard let control = RemoteControl(rawValue: key),
                  let function = FunctionID(rawValue: value) else { continue }
            assignments[control] = function
        }
        self.init(assignments: assignments)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        let raw = Dictionary(uniqueKeysWithValues: assignments.map { ($0.key.rawValue, $0.value.rawValue) })
        try container.encode(raw)
    }
}

