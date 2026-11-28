import Foundation

/// Turns raw button edges into single-button and one-modifier chord events.
/// The modifier's own tap is deferred until release so a chord never fires it.
public struct ButtonChordTracker: Sendable {
    public private(set) var modifier: RemoteControl?

    private var modifierDown = false
    private var modifierStarted = 0.0
    private var modifierUsed = false
    private var active: [RemoteControl: InputTrigger] = [:]

    public init(modifier: RemoteControl? = .mute) {
        self.modifier = modifier
    }

    public mutating func setModifier(_ control: RemoteControl?) {
        guard modifier != control else { return }
        reset()
        modifier = control
    }

    /// - Parameter modifierDragEngaged: passed only for the modifier's release.
    ///   A drag claims the hold just like a button chord and suppresses its tap.
    public mutating func ingest(
        _ event: RemoteEvent,
        at time: TimeInterval,
        modifierDragEngaged: Bool = false
    ) -> [RecognizedInput] {
        if event.control == modifier {
            switch event.phase {
            case .began:
                modifierDown = true
                modifierStarted = time
                modifierUsed = false
                return []
            case .ended:
                guard modifierDown else { return [] }
                modifierDown = false
                let claimed =
                    modifierUsed || modifierDragEngaged
                    || time - modifierStarted >= ModifierHold.longPressThreshold
                modifierUsed = false
                guard !claimed else { return [] }
                let trigger = InputTrigger.button(event.control)
                return [
                    RecognizedInput(trigger: trigger, phase: .began),
                    RecognizedInput(trigger: trigger, phase: .ended),
                ]
            }
        }

        switch event.phase {
        case .began:
            let heldModifier = modifierDown ? modifier : nil
            let trigger = InputTrigger.button(event.control, modifier: heldModifier)
            active[event.control] = trigger
            if heldModifier != nil { modifierUsed = true }
            return [RecognizedInput(trigger: trigger, phase: .began)]
        case .ended:
            guard let trigger = active.removeValue(forKey: event.control) else { return [] }
            return [RecognizedInput(trigger: trigger, phase: .ended)]
        }
    }

    public mutating func reset() {
        modifierDown = false
        modifierStarted = 0
        modifierUsed = false
        active.removeAll()
    }
}
