import CLazyClickTouch
import CoreGraphics
import Foundation
import LazyClickCore
import QuartzCore
import os

/// Turns the remote's touch surface into pointer movement, scrolling, and drags.
///
/// Touch frames arrive off the main thread. Button edges arrive on the main
/// actor. Both sides share one lock. Posts are enqueued under that lock so a
/// drag from the touch thread cannot land after the button has already been released.
nonisolated final class PointerEngine: @unchecked Sendable {
    private let log = Logger(subsystem: "com.kxq.LazyClick", category: "pointer")
    private let lock = NSLock()
    private var gesture = TouchGesture()
    private var bindingLeft = false
    private var bindingRight = false
    private var dragHolding = false
    private var modifierDragEngaged = false
    private var postedLeft = false
    private var postedRight = false
    private var scrollRemainder = WheelRemainder()
    private var momentumOpen = false
    private var inertiaTimer: DispatchSourceTimer?
    private let postQueue = DispatchQueue(label: "com.kxq.LazyClick.pointer-post")

    func setSpeed(_ speed: Double) {
        lock.lock()
        gesture.setPointerSpeed(speed)
        lock.unlock()
    }

    func setDragSensitivity(_ sensitivity: Double) {
        lock.lock()
        gesture.setDragSensitivity(sensitivity)
        lock.unlock()
    }

    func setDoubleTapGap(_ gap: TimeInterval) {
        lock.lock()
        gesture.setDoubleTapGap(gap)
        lock.unlock()
    }

    func setButton(_ button: CGMouseButton, down: Bool) {
        lock.lock()
        switch button {
        case .left: bindingLeft = down
        case .right: bindingRight = down
        default:
            lock.unlock()
            return
        }
        let outgoing = absorb([])
        commit(outgoing)
        lock.unlock()
    }

    /// `modifier` is the button that turns a slide into a left-button drag.
    /// Every other held button locks the surface so the click cannot move the pointer.
    /// Clears the "this hold dragged" flag at the start of a modifier press.
    func prepareModifierHold() {
        lock.lock()
        modifierDragEngaged = false
        lock.unlock()
    }

    /// Whether the current modifier hold engaged a drag. Reading it clears the flag.
    func takeModifierDrag() -> Bool {
        lock.lock()
        let engaged = modifierDragEngaged
        modifierDragEngaged = false
        lock.unlock()
        return engaged
    }

    func notePressed(_ pressed: Set<RemoteControl>, modifier: RemoteControl?) {
        let time = CACurrentMediaTime()
        let modifierDown = modifier.map { pressed.contains($0) } ?? false
        let locked = pressed.contains { control in
            if control == modifier { return false }
            // Direction keys extend the selection instead of cancelling the drag.
            if modifierDown, control.nudgesSelection { return false }
            return true
        }
        lock.lock()
        var effects = gesture.setModifierDown(modifierDown, at: time)
        effects += gesture.setSurfaceLocked(locked, at: time)
        let ticking = gesture.needsTick
        let outgoing = absorb(effects)
        commit(outgoing)
        lock.unlock()
        syncTimer(ticking)
    }

    func releaseAll() {
        lock.lock()
        bindingLeft = false
        bindingRight = false
        dragHolding = false
        let effects = gesture.reset()
        let outgoing = absorb(effects)
        commit(outgoing)
        lock.unlock()
        stopTimer()
    }

    /// Drops a click or scroll that was held across sleep. Mouse-ups are posted
    /// separately, because the HID connection itself is gone.
    func prepareForWake() {
        lock.lock()
        bindingLeft = false
        bindingRight = false
        dragHolding = false
        postedLeft = false
        postedRight = false
        let effects = gesture.reset()
        let outgoing = absorb(effects).filter { event in
            if case .button = event { return false }
            return true
        }
        commit(outgoing)
        lock.unlock()
        stopTimer()
    }

    func ingest(_ samples: UnsafePointer<LCTouchCSample>?, count: Int) {
        let time = CACurrentMediaTime()
        lock.lock()
        let effects = gesture.ingest(observation(samples, count: count, time: time))
        let ticking = gesture.needsTick
        let outgoing = absorb(effects)
        commit(outgoing)
        lock.unlock()
        syncTimer(ticking)
    }

    private func observation(
        _ samples: UnsafePointer<LCTouchCSample>?,
        count: Int,
        time: TimeInterval
    ) -> TouchObservation {
        guard let samples, count > 0 else { return .lifted(time) }
        var active: TouchContact?
        var activeCount = 0
        for index in 0..<count {
            let sample = samples[index]
            guard sample.phase == 1 || sample.phase == 2 else { continue }
            activeCount += 1
            if activeCount == 1 {
                active = TouchContact(x: sample.x, y: sample.y, time: time)
            }
        }
        if activeCount > 1 { return .interrupted(time) }
        if let active { return .contact(active) }
        return .lifted(time)
    }

    private func absorb(_ effects: [SurfaceEffect]) -> [Outgoing] {
        for effect in effects {
            guard case .drag(let stroke) = effect else { continue }
            switch stroke.phase {
            case .began:
                dragHolding = true
                modifierDragEngaged = true
                log.info("drag began")
            case .ended: dragHolding = false
            case .changed: break
            }
        }

        var downs: [Outgoing] = []
        var ups: [Outgoing] = []
        let wantLeft = bindingLeft || dragHolding
        let wantRight = bindingRight
        if wantLeft != postedLeft {
            postedLeft = wantLeft
            if wantLeft {
                downs.append(.button(.left, true))
            } else {
                ups.append(.button(.left, false))
            }
        }
        if wantRight != postedRight {
            postedRight = wantRight
            if wantRight {
                downs.append(.button(.right, true))
            } else {
                ups.append(.button(.right, false))
            }
        }

        var body: [Outgoing] = []
        for effect in effects {
            switch effect {
            case .pointer(let delta):
                body.append(.move(delta, postedLeft, postedRight))
            case .scroll(let stroke):
                if let scroll = encodeScroll(stroke) {
                    body.append(scroll)
                }
            case .drag(let stroke):
                if stroke.phase == .changed {
                    body.append(.move(stroke.delta, true, false))
                }
            case .click:
                if !wantLeft {
                    body.append(.click)
                }
            case .doubleClick:
                if !wantLeft {
                    body.append(.doubleClick)
                }
            }
        }
        return downs + body + ups
    }

    private func encodeScroll(_ stroke: ScrollStroke) -> Outgoing? {
        let scrollPhase: Int64
        let momentumPhase: Int64
        let keepZero: Bool
        switch stroke.phase {
        case .began:
            momentumOpen = false
            scrollPhase = 1
            momentumPhase = 0
            keepZero = true
        case .changed:
            scrollPhase = 2
            momentumPhase = 0
            keepZero = false
        case .ended:
            scrollRemainder = WheelRemainder()
            momentumOpen = false
            return .scroll(wheel1: 0, wheel2: 0, scrollPhase: 4, momentumPhase: 0)
        case .momentum:
            let opening = !momentumOpen
            momentumOpen = true
            scrollPhase = 0
            momentumPhase = opening ? 1 : 2
            keepZero = opening
        case .momentumEnded:
            scrollRemainder = WheelRemainder()
            momentumOpen = false
            return .scroll(wheel1: 0, wheel2: 0, scrollPhase: 0, momentumPhase: 3)
        }

        let raw = ScrollWheel.deviceUnits(fingerDX: stroke.dx, fingerDY: stroke.dy)
        let vertical = scrollRemainder.vertical + raw.wheel1
        let horizontal = scrollRemainder.horizontal + raw.wheel2
        let wheel1 = Int32(vertical.rounded(.towardZero))
        let wheel2 = Int32(horizontal.rounded(.towardZero))
        scrollRemainder.vertical = vertical - Double(wheel1)
        scrollRemainder.horizontal = horizontal - Double(wheel2)
        if wheel1 == 0, wheel2 == 0, !keepZero { return nil }
        return .scroll(wheel1: wheel1, wheel2: wheel2, scrollPhase: scrollPhase, momentumPhase: momentumPhase)
    }

    private func deliver(_ outgoing: [Outgoing]) {
        for event in outgoing {
            switch event {
            case .button(let button, let down):
                postButton(button, down: down)
            case .move(let delta, let left, let right):
                postMove(delta, left: left, right: right)
            case .scroll(let wheel1, let wheel2, let scrollPhase, let momentumPhase):
                if scrollPhase == 1 {
                    log.info("scroll began")
                }
                EventPoster.postScroll(
                    wheel1: wheel1,
                    wheel2: wheel2,
                    scrollPhase: scrollPhase,
                    momentumPhase: momentumPhase
                )
            case .click:
                postClick()
            case .doubleClick:
                postClick(clickCount: 2)
            }
        }
    }

    private func syncTimer(_ running: Bool) {
        if running {
            startTimer()
        } else {
            stopTimer()
        }
    }

    private func startTimer() {
        lock.lock()
        if inertiaTimer != nil {
            lock.unlock()
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        inertiaTimer = timer
        lock.unlock()
        timer.schedule(deadline: .now() + .milliseconds(8), repeating: .milliseconds(8))
        timer.setEventHandler { [weak self] in
            self?.stepInertia()
        }
        timer.resume()
    }

    private func stopTimer() {
        lock.lock()
        let timer = inertiaTimer
        inertiaTimer = nil
        lock.unlock()
        timer?.cancel()
    }

    private func stepInertia() {
        lock.lock()
        let effects = gesture.tick(at: CACurrentMediaTime())
        let ticking = gesture.needsTick
        let outgoing = absorb(effects)
        commit(outgoing)
        lock.unlock()
        if !ticking {
            stopTimer()
        }
    }

    /// Call with `lock` held. Submission order is absorb order.
    private func commit(_ outgoing: [Outgoing]) {
        guard !outgoing.isEmpty else { return }
        postQueue.async { [weak self] in
            self?.deliver(outgoing)
        }
    }

    private func postClick(clickCount: Int64 = 1) {
        guard let location = EventPoster.cursorLocation() else { return }
        log.info("tap click \(clickCount)")
        for count in 1...clickCount {
            EventPoster.postMouse(.leftMouseDown, at: location, button: .left, clickCount: count)
            EventPoster.postMouse(.leftMouseUp, at: location, button: .left, clickCount: count)
        }
    }

    private func postButton(_ button: CGMouseButton, down: Bool) {
        guard button == .left || button == .right else { return }
        // A dropped mouse-up leaves the button down for every app. Release at a
        // fallback point rather than skip the up when the cursor cannot be read.
        guard let location = EventPoster.cursorLocation() else {
            if !down {
                let type: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
                EventPoster.postMouse(type, at: .zero, button: button)
            }
            return
        }
        let type: CGEventType =
            switch (button, down) {
            case (.left, true): .leftMouseDown
            case (.left, false): .leftMouseUp
            case (.right, true): .rightMouseDown
            default: .rightMouseUp
            }
        EventPoster.postMouse(type, at: location, button: button)
    }

    private func postMove(_ delta: PointerDelta, left: Bool, right: Bool) {
        guard abs(delta.dx) > 0.05 || abs(delta.dy) > 0.05 else { return }
        guard let location = EventPoster.cursorLocation() else { return }
        let next = CGPoint(x: location.x + delta.dx, y: location.y + delta.dy)
        let type: CGEventType
        let button: CGMouseButton
        if left {
            type = .leftMouseDragged
            button = .left
        } else if right {
            type = .rightMouseDragged
            button = .right
        } else {
            type = .mouseMoved
            button = .left
        }
        EventPoster.postMouse(
            type,
            at: next,
            button: button,
            delta: CGPoint(x: delta.dx, y: delta.dy)
        )
    }
}

private enum Outgoing {
    case button(CGMouseButton, Bool)
    case move(PointerDelta, Bool, Bool)
    case scroll(wheel1: Int32, wheel2: Int32, scrollPhase: Int64, momentumPhase: Int64)
    case click
    case doubleClick
}

private struct WheelRemainder {
    var vertical = 0.0
    var horizontal = 0.0
}
