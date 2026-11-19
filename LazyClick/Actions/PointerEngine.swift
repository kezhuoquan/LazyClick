import CoreGraphics
import Foundation
import LazyClickCore

nonisolated final class PointerEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var math = PointerMath()
    private var previous: PointerSample?
    private var leftDown = false
    private var rightDown = false
    private var frozenUntil = Date.distantPast

    func setSpeed(_ speed: Double) {
        lock.lock()
        math.tuning.speed = speed
        lock.unlock()
    }

    func freeze(for interval: TimeInterval) {
        lock.lock()
        frozenUntil = Date().addingTimeInterval(interval)
        lock.unlock()
    }

    func setButton(_ button: CGMouseButton, down: Bool) {
        lock.lock()
        switch button {
        case .left: leftDown = down
        case .right: rightDown = down
        default: break
        }
        lock.unlock()
        postButton(button, down: down)
    }

    func releaseAll() {
        let left: Bool
        let right: Bool
        lock.lock()
        left = leftDown
        right = rightDown
        leftDown = false
        rightDown = false
        previous = nil
        lock.unlock()
        if left { postButton(.left, down: false) }
        if right { postButton(.right, down: false) }
    }

    func lift() {
        lock.lock()
        previous = nil
        lock.unlock()
    }

    /// Drops a click that was held across sleep so the next touch does not drag.
    func prepareForWake() {
        lock.lock()
        leftDown = false
        rightDown = false
        previous = nil
        frozenUntil = .distantPast
        lock.unlock()
    }

    func ingest(_ samples: UnsafePointer<LCTouchCSample>?, count: Int) {
        guard let samples, count > 0 else {
            lift()
            return
        }
        var active: PointerSample?
        var activeCount = 0
        for index in 0..<count {
            let sample = samples[index]
            guard sample.phase == 1 || sample.phase == 2 else { continue }
            activeCount += 1
            active = PointerSample(x: sample.x, y: sample.y)
        }
        guard activeCount == 1, let active else {
            lift()
            return
        }
        move(to: active)
    }

    private func move(to sample: PointerSample) {
        let action: PendingMove
        lock.lock()
        action = consume(sample)
        lock.unlock()
        if case .move(let delta, let left, let right) = action {
            postMove(delta, left: left, right: right)
        }
    }

    private func consume(_ sample: PointerSample) -> PendingMove {
        guard let origin = previous else {
            previous = sample
            return .none
        }
        switch math.step(from: origin, to: sample) {
        case .ignore:
            return .none
        case .reset:
            previous = sample
            return .none
        case .move(let delta):
            previous = sample
            if Date() < frozenUntil { return .none }
            return .move(delta, leftDown, rightDown)
        }
    }

    private func postButton(_ button: CGMouseButton, down: Bool) {
        guard button == .left || button == .right else { return }
        guard let location = EventPoster.cursorLocation() else { return }
        let type: CGEventType = switch (button, down) {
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

private enum PendingMove {
    case none
    case move(PointerDelta, Bool, Bool)
}
