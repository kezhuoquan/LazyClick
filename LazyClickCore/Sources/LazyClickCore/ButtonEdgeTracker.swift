/// Collapses mirrored HID reports so a physical press emits one began and one ended.
public struct ButtonEdgeTracker: Sendable {
    private var down: [RemoteControl: Bool] = [:]

    public init() {}

    public mutating func edge(control: RemoteControl, pressed: Bool) -> InputPhase? {
        if down[control] == pressed { return nil }
        down[control] = pressed
        return pressed ? .began : .ended
    }

    public mutating func reset() {
        down.removeAll()
    }
}
