import Foundation

/// One contacting finger, in the touch surface's normalized coordinates.
public struct TouchContact: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var time: TimeInterval

    public init(x: Double, y: Double, time: TimeInterval) {
        self.x = x
        self.y = y
        self.time = time
    }
}

/// What the touch surface reported for one frame.
public enum TouchObservation: Equatable, Sendable {
    /// Every finger has left the surface.
    case lifted(TimeInterval)
    /// Exactly one finger is down.
    case contact(TouchContact)
    /// Two or more fingers. Not a gesture on this remote; wait until the surface clears.
    case interrupted(TimeInterval)
}

/// A decision the gesture recognizer wants the pointer engine to perform.
public enum SurfaceEffect: Equatable, Sendable {
    case pointer(PointerDelta)
    case scroll(ScrollStroke)
    case drag(DragStroke)
    /// A single left click, posted only after a tap is known not to be a double-tap.
    case click
    /// A double left click, posted when the second qualifying tap lifts.
    case doubleClick
}

/// Finger-space scroll. Positive `dx` is a finger moving right; positive `dy` is a finger moving up.
public struct ScrollStroke: Equatable, Sendable {
    public var dx: Double
    public var dy: Double
    public var phase: Phase

    public enum Phase: Equatable, Sendable {
        case began
        case changed
        case ended
        case momentum
        case momentumEnded
    }

    public init(dx: Double, dy: Double, phase: Phase) {
        self.dx = dx
        self.dy = dy
        self.phase = phase
    }
}

public struct DragStroke: Equatable, Sendable {
    public var delta: PointerDelta
    public var phase: Phase

    public enum Phase: Equatable, Sendable {
        case began
        case changed
        case ended
    }

    public init(delta: PointerDelta, phase: Phase) {
        self.delta = delta
        self.phase = phase
    }
}

/// Whether a media key used as the drag modifier should keep its own function.
///
/// A quick tap still plays, mutes, or changes volume. A hold — or a press that
/// actually dragged — does not, so the modifier does not fight the gesture.
public enum ModifierHold {
    public static let longPressThreshold: TimeInterval = 0.4

    public static func suppressesOwnFunction(duration: TimeInterval, dragEngaged: Bool) -> Bool {
        dragEngaged || duration >= longPressThreshold
    }
}

/// Device-direction scroll units. AppKit inverts these when natural scrolling is on,
/// which is what makes the gesture follow the same setting as the built-in trackpad.
public enum ScrollWheel {
    public static func deviceUnits(fingerDX: Double, fingerDY: Double) -> (wheel1: Double, wheel2: Double) {
        // Positive wheel1 reveals content above. Positive wheel2 reveals content to the left.
        // A finger moving up is therefore +wheel1; a finger moving right is −wheel2.
        (wheel1: fingerDY, wheel2: -fingerDX)
    }
}

public struct GestureTuning: Equatable, Sendable {
    public var tapTravel: Double
    public var tapDuration: TimeInterval
    public var doubleTapGap: TimeInterval
    public var doubleTapDistance: Double
    public var scrollCommit: Double
    public var dragCommit: Double
    public var axisRatio: Double
    public var scrollScale: Double
    public var scrollGainDistance: Double
    public var scrollGainMax: Double
    public var inertiaDecay: Double
    public var inertiaStart: Double
    public var inertiaStop: Double

    public init(
        tapTravel: Double,
        tapDuration: TimeInterval,
        doubleTapGap: TimeInterval,
        doubleTapDistance: Double,
        scrollCommit: Double,
        dragCommit: Double,
        axisRatio: Double,
        scrollScale: Double,
        scrollGainDistance: Double,
        scrollGainMax: Double,
        inertiaDecay: Double,
        inertiaStart: Double,
        inertiaStop: Double
    ) {
        self.tapTravel = tapTravel
        self.tapDuration = tapDuration
        self.doubleTapGap = doubleTapGap
        self.doubleTapDistance = doubleTapDistance
        self.scrollCommit = scrollCommit
        self.dragCommit = dragCommit
        self.axisRatio = axisRatio
        self.scrollScale = scrollScale
        self.scrollGainDistance = scrollGainDistance
        self.scrollGainMax = scrollGainMax
        self.inertiaDecay = inertiaDecay
        self.inertiaStart = inertiaStart
        self.inertiaStop = inertiaStop
    }

    public static let standard = GestureTuning(
        tapTravel: 0.03,
        tapDuration: 0.28,
        doubleTapGap: 0.45,
        doubleTapDistance: 0.22,
        scrollCommit: 0.022,
        dragCommit: 0.03,
        axisRatio: 1.35,
        scrollScale: 1600,
        scrollGainDistance: 0.04,
        scrollGainMax: 0.6,
        inertiaDecay: 4.2,
        inertiaStart: 140,
        inertiaStop: 50
    )
}

/// Single-finger gestures for the remote's small touch surface.
///
/// A slide moves the pointer. A quick tap followed by a second contact that
/// slides scrolls, and the pointer stays put. Two qualifying taps emit a double
/// click when the second tap lifts. Holding the drag modifier and sliding holds
/// the left mouse button. Lifting the finger does not release it while the modifier
/// stays down, so a selection can continue. A lone tap becomes a left click only
/// after the double-tap window passes, so it cannot steal a scroll. A physical
/// button other than that modifier locks the pointer until the finger lifts.
public struct TouchGesture: Sendable {
    public private(set) var hasMomentum = false
    public private(set) var hasDeferredClick = false

    public var needsTick: Bool { hasMomentum || hasDeferredClick }

    private var pointer: PointerMath
    private var dragPointer: PointerMath
    private var tuning: GestureTuning
    private var modifierDown = false
    private var surfaceLocked = false
    private var blockedUntilLift = false
    private var contact: TouchContact?
    private var phase: Phase = .idle
    private var momentum: Momentum?

    public init(pointer: PointerTuning = .standard, tuning: GestureTuning = .standard) {
        self.pointer = PointerMath(tuning: pointer)
        self.dragPointer = PointerMath(tuning: pointer)
        self.tuning = tuning
    }

    public mutating func setPointerSpeed(_ speed: Double) {
        pointer.tuning.speed = speed
    }

    /// Drag sensitivity is independent of ordinary pointer speed.
    public mutating func setDragSensitivity(_ sensitivity: Double) {
        dragPointer.tuning.speed = sensitivity
    }

    public mutating func setDoubleTapGap(_ gap: TimeInterval) {
        tuning.doubleTapGap = gap
    }

    public mutating func setModifierDown(_ down: Bool, at time: TimeInterval) -> [SurfaceEffect] {
        guard down != modifierDown else { return [] }
        modifierDown = down
        if down {
            discardDeferredClick()
            guard !surfaceLocked, !blockedUntilLift, let contact else { return [] }
            switch phase {
            case .moving, .armed, .idle, .pending:
                phase = .dragging(DragSession(origin: contact, last: contact, engaged: false))
            case .scrolling, .dragging, .ignoring:
                break
            }
            return []
        }
        guard case .dragging(let session) = phase else { return [] }
        phase = contact == nil ? .idle : .ignoring
        guard session.engaged else { return [] }
        return [.drag(DragStroke(delta: .zero, phase: .ended))]
    }

    public mutating func setSurfaceLocked(_ locked: Bool, at time: TimeInterval) -> [SurfaceEffect] {
        guard locked != surfaceLocked else { return [] }
        surfaceLocked = locked
        if locked {
            discardDeferredClick()
            let effects = cancelActive(at: time, allowInertia: false)
            phase = (contact == nil && !blockedUntilLift) ? .idle : .ignoring
            return effects
        }
        if contact == nil, !blockedUntilLift, case .ignoring = phase {
            phase = .idle
        }
        return []
    }

    public mutating func ingest(_ observation: TouchObservation) -> [SurfaceEffect] {
        switch observation {
        case .lifted(let time):
            return lift(at: time)
        case .interrupted(let time):
            return interrupt(at: time)
        case .contact(let sample):
            return receive(sample)
        }
    }

    public mutating func tick(at time: TimeInterval) -> [SurfaceEffect] {
        var effects = resolveDeferredClick(at: time)
        guard var coast = momentum else { return effects }
        let dt = min(max(time - coast.lastTime, 0), 0.05)
        guard dt > 0 else { return effects }
        let keep = exp(-tuning.inertiaDecay * dt)
        coast.velocity = PointerDelta(dx: coast.velocity.dx * keep, dy: coast.velocity.dy * keep)
        coast.lastTime = time
        let dx = coast.velocity.dx * dt
        let dy = coast.velocity.dy * dt
        let speed = hypot(coast.velocity.dx, coast.velocity.dy)
        if speed < tuning.inertiaStop {
            momentum = nil
            hasMomentum = false
            effects.append(.scroll(ScrollStroke(dx: dx, dy: dy, phase: .momentumEnded)))
            return effects
        }
        momentum = coast
        effects.append(.scroll(ScrollStroke(dx: dx, dy: dy, phase: .momentum)))
        return effects
    }

    public mutating func reset() -> [SurfaceEffect] {
        let effects = cancelActive(at: contact?.time ?? momentum?.lastTime ?? 0, allowInertia: false)
        contact = nil
        blockedUntilLift = false
        hasDeferredClick = false
        phase = .idle
        return effects
    }

    private mutating func receive(_ sample: TouchContact) -> [SurfaceEffect] {
        if blockedUntilLift || surfaceLocked {
            discardDeferredClick()
            contact = sample
            phase = .ignoring
            return []
        }
        let previous = contact
        contact = sample
        if previous == nil {
            return begin(sample)
        }
        return move(to: sample)
    }

    private mutating func begin(_ sample: TouchContact) -> [SurfaceEffect] {
        let effects = endMomentum()
        if modifierDown {
            discardDeferredClick()
            if case .dragging(var session) = phase, session.engaged {
                // Finger came back down while the modifier is still held. Continue the
                // same drag so a selection can cross a lift on the small surface.
                session.origin = sample
                session.last = sample
                phase = .dragging(session)
                return effects
            }
            phase = .dragging(DragSession(origin: sample, last: sample, engaged: false))
            return effects
        }
        if case .pending(let tap) = phase,
            sample.time - tap.liftedAt <= tuning.doubleTapGap,
            distance(tap.at, sample) <= tuning.doubleTapDistance
        {
            hasDeferredClick = false
            phase = .armed(Armed(origin: sample))
            return effects
        }
        let click = resolveDeferredClick(at: sample.time, immediate: true)
        phase = .moving(Tracking(origin: sample, last: sample, couldBeTap: true))
        return effects + click
    }

    private mutating func move(to sample: TouchContact) -> [SurfaceEffect] {
        switch phase {
        case .ignoring, .idle, .pending:
            return []
        case .armed(var armed):
            let travel = distance(armed.origin, sample)
            let held = sample.time - armed.origin.time
            if travel > tuning.tapTravel || held > tuning.tapDuration {
                armed.couldBeDoubleTap = false
            }
            phase = .armed(armed)
            guard travel >= tuning.scrollCommit else { return [] }
            let locked = axis(from: armed.origin, to: sample)
            let delta = scrollDelta(from: armed.origin, to: sample, axis: locked)
            let dt = clampedDelta(sample.time - armed.origin.time)
            phase = .scrolling(
                ScrollSession(
                    last: sample,
                    axis: locked,
                    velocity: PointerDelta(dx: delta.dx / dt, dy: delta.dy / dt)
                ))
            return [.scroll(ScrollStroke(dx: delta.dx, dy: delta.dy, phase: .began))]
        case .moving(var tracking):
            if tracking.couldBeTap {
                let travel = distance(tracking.origin, sample)
                let held = sample.time - tracking.origin.time
                if travel <= tuning.tapTravel, held <= tuning.tapDuration {
                    tracking.last = sample
                    phase = .moving(tracking)
                    return []
                }
                tracking.couldBeTap = false
                phase = .moving(tracking)
                return pointerMove(from: tracking.origin, to: sample, tracking: &tracking)
            }
            return pointerMove(from: tracking.last, to: sample, tracking: &tracking)
        case .scrolling(var session):
            let delta = scrollDelta(from: session.last, to: sample, axis: session.axis)
            let dt = clampedDelta(sample.time - session.last.time)
            let instant = PointerDelta(dx: delta.dx / dt, dy: delta.dy / dt)
            session.velocity = PointerDelta(
                dx: session.velocity.dx * 0.35 + instant.dx * 0.65,
                dy: session.velocity.dy * 0.35 + instant.dy * 0.65
            )
            session.last = sample
            phase = .scrolling(session)
            if abs(delta.dx) < 0.01, abs(delta.dy) < 0.01 { return [] }
            return [.scroll(ScrollStroke(dx: delta.dx, dy: delta.dy, phase: .changed))]
        case .dragging(var session):
            if !session.engaged, distance(session.origin, sample) < tuning.dragCommit {
                return []
            }
            switch dragPointer.step(
                from: PointerSample(x: session.last.x, y: session.last.y),
                to: PointerSample(x: sample.x, y: sample.y)
            ) {
            case .ignore:
                phase = .dragging(session)
                return []
            case .reset:
                session.last = sample
                session.origin = sample
                phase = .dragging(session)
                return []
            case .move(let delta):
                session.last = sample
                if session.engaged {
                    phase = .dragging(session)
                    return [.drag(DragStroke(delta: delta, phase: .changed))]
                }
                session.engaged = true
                phase = .dragging(session)
                return [
                    .drag(DragStroke(delta: .zero, phase: .began)),
                    .drag(DragStroke(delta: delta, phase: .changed)),
                ]
            }
        }
    }

    private mutating func pointerMove(
        from origin: TouchContact,
        to sample: TouchContact,
        tracking: inout Tracking
    ) -> [SurfaceEffect] {
        switch pointer.step(
            from: PointerSample(x: origin.x, y: origin.y),
            to: PointerSample(x: sample.x, y: sample.y)
        ) {
        case .ignore:
            tracking.last = origin
            phase = .moving(tracking)
            return []
        case .reset:
            tracking.last = sample
            tracking.origin = sample
            phase = .moving(tracking)
            return []
        case .move(let delta):
            tracking.last = sample
            phase = .moving(tracking)
            return [.pointer(delta)]
        }
    }

    private mutating func lift(at time: TimeInterval) -> [SurfaceEffect] {
        let previous = contact
        contact = nil
        if blockedUntilLift {
            blockedUntilLift = false
            phase = .idle
            return []
        }
        switch phase {
        case .moving(let tracking):
            if tracking.couldBeTap,
                let previous,
                previous.time - tracking.origin.time <= tuning.tapDuration,
                distance(tracking.origin, previous) <= tuning.tapTravel
            {
                phase = .pending(Tap(at: tracking.origin, liftedAt: time))
                hasDeferredClick = true
                return []
            }
            phase = .idle
            return []
        case .armed(let armed):
            phase = .idle
            guard armed.couldBeDoubleTap,
                let previous,
                time - armed.origin.time <= tuning.tapDuration,
                distance(armed.origin, previous) <= tuning.tapTravel
            else {
                return []
            }
            return [.doubleClick]
        case .scrolling(let session):
            phase = .idle
            return endScroll(session, at: time, inertia: true)
        case .dragging(let session):
            if modifierDown {
                return []
            }
            phase = .idle
            return session.engaged ? [.drag(DragStroke(delta: .zero, phase: .ended))] : []
        case .ignoring:
            phase = .idle
            return []
        case .idle, .pending:
            return []
        }
    }

    private mutating func interrupt(at time: TimeInterval) -> [SurfaceEffect] {
        discardDeferredClick()
        blockedUntilLift = true
        contact = nil
        let effects = cancelActive(at: time, allowInertia: false)
        phase = .ignoring
        return effects
    }

    private mutating func endScroll(_ session: ScrollSession, at time: TimeInterval, inertia: Bool) -> [SurfaceEffect] {
        let effects = [SurfaceEffect.scroll(ScrollStroke(dx: 0, dy: 0, phase: .ended))]
        let speed = hypot(session.velocity.dx, session.velocity.dy)
        if inertia, speed >= tuning.inertiaStart {
            momentum = Momentum(velocity: session.velocity, lastTime: time)
            hasMomentum = true
        }
        return effects
    }

    /// A tap waits out the double-tap window before clicking. `immediate` is for a
    /// later contact that is already too far away to be the second tap.
    private mutating func resolveDeferredClick(at time: TimeInterval, immediate: Bool = false) -> [SurfaceEffect] {
        guard case .pending(let tap) = phase else {
            hasDeferredClick = false
            return []
        }
        guard immediate || time - tap.liftedAt > tuning.doubleTapGap else { return [] }
        phase = .idle
        hasDeferredClick = false
        return [.click]
    }

    private mutating func discardDeferredClick() {
        hasDeferredClick = false
        if case .pending = phase { phase = .idle }
    }

    private mutating func endMomentum() -> [SurfaceEffect] {
        guard momentum != nil else { return [] }
        momentum = nil
        hasMomentum = false
        return [.scroll(ScrollStroke(dx: 0, dy: 0, phase: .momentumEnded))]
    }

    private mutating func cancelActive(at time: TimeInterval, allowInertia: Bool) -> [SurfaceEffect] {
        var effects: [SurfaceEffect] = []
        switch phase {
        case .scrolling(let session):
            effects.append(contentsOf: endScroll(session, at: time, inertia: allowInertia))
        case .dragging(let session) where session.engaged:
            effects.append(.drag(DragStroke(delta: .zero, phase: .ended)))
        default:
            break
        }
        if !allowInertia {
            effects.append(contentsOf: endMomentum())
        }
        return effects
    }

    private func scrollDelta(from: TouchContact, to: TouchContact, axis: ScrollAxis) -> PointerDelta {
        var dx = to.x - from.x
        var dy = to.y - from.y
        switch axis {
        case .vertical: dx = 0
        case .horizontal: dy = 0
        case .free: break
        }
        let magnitude = hypot(dx, dy)
        let extra = min(magnitude / max(tuning.scrollGainDistance, 0.0001), tuning.scrollGainMax)
        let factor = tuning.scrollScale * (1 + extra)
        return PointerDelta(dx: dx * factor, dy: dy * factor)
    }

    private func axis(from: TouchContact, to: TouchContact) -> ScrollAxis {
        let dx = abs(to.x - from.x)
        let dy = abs(to.y - from.y)
        if dx > dy * tuning.axisRatio { return .horizontal }
        if dy > dx * tuning.axisRatio { return .vertical }
        return .free
    }

    private func distance(_ a: TouchContact, _ b: TouchContact) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return hypot(dx, dy)
    }

    private func clampedDelta(_ dt: TimeInterval) -> TimeInterval {
        min(max(dt, 1.0 / 240), 0.05)
    }

    private enum Phase {
        case idle
        case moving(Tracking)
        case pending(Tap)
        case armed(Armed)
        case scrolling(ScrollSession)
        case dragging(DragSession)
        case ignoring
    }

    private struct Tracking {
        var origin: TouchContact
        var last: TouchContact
        var couldBeTap: Bool
    }

    private struct Tap {
        var at: TouchContact
        var liftedAt: TimeInterval
    }

    private struct Armed {
        var origin: TouchContact
        var couldBeDoubleTap = true
    }

    private struct ScrollSession {
        var last: TouchContact
        var axis: ScrollAxis
        var velocity: PointerDelta
    }

    private struct DragSession {
        var origin: TouchContact
        var last: TouchContact
        var engaged: Bool
    }

    private struct Momentum {
        var velocity: PointerDelta
        var lastTime: TimeInterval
    }

    private enum ScrollAxis {
        case vertical
        case horizontal
        case free
    }
}
