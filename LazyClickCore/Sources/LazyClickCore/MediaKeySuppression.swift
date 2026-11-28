import Foundation

/// Decides which system media events belong to a remote modifier or chord.
///
/// HID callbacks and system media events can arrive in either order. A possible
/// match is delayed briefly unless the remote has already claimed it. The event
/// tap owns the pending events; this type owns only the claim and replay state.
public struct MediaKeySuppression: Sendable {
    public struct Token: Equatable, Sendable {
        public let control: RemoteControl
        fileprivate let id: Int
    }

    public enum Decision: Equatable, Sendable {
        /// The event is unrelated to the current modifier or chord.
        case pass
        /// The remote claimed the event, or its release is still being drained.
        case drop
        /// Consume the event for now and ask about replaying it with the token.
        case delay(Token)
    }

    private static let lateEventWindow: TimeInterval = 0.12

    public private(set) var modifier: RemoteControl?
    private var modifierDown = false
    private var claimed: Set<RemoteControl> = []
    private var discardUntil: [RemoteControl: TimeInterval] = [:]
    private var latestTokens: [RemoteControl: Int] = [:]
    private var nextToken = 0

    public init(modifier: RemoteControl? = nil) {
        self.modifier = modifier
    }

    public mutating func setModifier(_ control: RemoteControl?) {
        modifier = control
        reset()
    }

    /// Clears transient input without changing the configured modifier.
    public mutating func reset() {
        modifierDown = false
        claimed.removeAll()
        discardUntil.removeAll()
        latestTokens.removeAll()
    }

    /// Claims a modifier immediately, or another control while it is held.
    /// Returns whether pending events for this control should be invalidated.
    @discardableResult
    public mutating func hidBegan(_ control: RemoteControl, at time: TimeInterval) -> Bool {
        if control == modifier { modifierDown = true }
        guard control == modifier || modifierDown else { return false }
        claimed.insert(control)
        discardUntil[control] = nil
        latestTokens[control] = nil
        return true
    }

    /// Keeps each chord claimed until its own release, even if the modifier lifts first.
    /// Returns whether pending events for this control should be invalidated.
    @discardableResult
    public mutating func hidEnded(_ control: RemoteControl, at time: TimeInterval) -> Bool {
        if control == modifier { modifierDown = false }
        guard claimed.remove(control) != nil else { return false }
        discardUntil[control] = time + Self.lateEventWindow
        latestTokens[control] = nil
        return true
    }

    /// Invalidates pending events and drains late events from every active control.
    public mutating func cancel(at time: TimeInterval) {
        var active = claimed
        if let modifier { active.insert(modifier) }
        reset()
        for control in active {
            discardUntil[control] = time + Self.lateEventWindow
        }
    }

    public mutating func consume(_ control: RemoteControl, at time: TimeInterval) -> Decision {
        let isClaimed = claimed.contains(control)
        let isDiscarding = time < (discardUntil[control] ?? 0)
        guard control == modifier || modifierDown || isClaimed || isDiscarding else {
            return .pass
        }
        guard !isClaimed, !isDiscarding else { return .drop }

        nextToken += 1
        let token = Token(control: control, id: nextToken)
        latestTokens[control] = token.id
        return .delay(token)
    }

    /// A delayed event is replayed only if no remote HID edge subsequently claimed it.
    public mutating func shouldReplayPending(_ token: Token, at time: TimeInterval) -> Bool {
        guard latestTokens[token.control] == token.id else { return false }
        guard !claimed.contains(token.control),
            time >= (discardUntil[token.control] ?? 0)
        else { return false }
        latestTokens[token.control] = nil
        return true
    }
}
