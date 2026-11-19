public struct Dispatcher: Sendable {
    public struct Invocation: Equatable, Sendable {
        public var function: FunctionID
        public var phase: InputPhase

        public init(function: FunctionID, phase: InputPhase) {
            self.function = function
            self.phase = phase
        }
    }

    public init() {}

    public func invocation(for event: RemoteEvent, map: BindingMap) -> Invocation? {
        guard let function = map.function(for: event.control) else { return nil }
        return Invocation(function: function, phase: event.phase)
    }
}
