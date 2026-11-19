import AppKit
import CoreGraphics
import os

/// Injects pointer and keyboard events, including after sleep.
///
/// The remote keeps reporting buttons across wake, but this process's HID
/// injection connection does not. Posts to `cghidEventTap` are then ignored,
/// so a sensed press no longer clicks, drags, or types. After wake, events go
/// in through the session tap with a combined-session source. A listen-only
/// tap is held open so WindowServer keeps the posting connection.
nonisolated enum EventPoster {
    private static let log = Logger(subsystem: "com.kxq.LazyClick", category: "events")
    private static let state = State()

    static func rememberAppKitCursor() {
        guard Thread.isMainThread else { return }
        let cocoa = NSEvent.mouseLocation
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 0
        guard height > 0 else { return }
        let point = CGPoint(x: cocoa.x, y: height - cocoa.y)
        state.lock.lock()
        state.appKitCursor = point
        state.lock.unlock()
    }

    static func cursorLocation() -> CGPoint? {
        if let point = CGEvent(source: nil)?.location {
            return point
        }
        if let point = CGEvent(source: makeSource(woke: true))?.location {
            return point
        }
        state.lock.lock()
        let fallback = state.appKitCursor
        state.lock.unlock()
        return fallback
    }

    static func reconnectAfterWake() {
        state.lock.lock()
        let already = state.woke
        state.woke = true
        state.lock.unlock()
        if !already {
            log.info("wake: HID injection dropped, posting through the session tap")
        }
        installKeepAliveTap()
        releaseStuckButtons()
    }

    static func ensureReady() {
        guard Thread.isMainThread else { return }
        state.lock.lock()
        let port = state.tapPort
        state.lock.unlock()
        if port == nil {
            installKeepAliveTap()
        } else if let port, !CGEvent.tapIsEnabled(tap: port) {
            CGEvent.tapEnable(tap: port, enable: true)
        }
    }

    static func postMouse(
        _ type: CGEventType,
        at point: CGPoint,
        button: CGMouseButton,
        delta: CGPoint? = nil
    ) {
        let woke = didWake
        guard let event = CGEvent(
            mouseEventSource: makeSource(woke: woke),
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: button
        ) else { return }
        if let delta {
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.x.rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.y.rounded()))
        }
        event.post(tap: woke ? .cgSessionEventTap : .cghidEventTap)
        guard woke, type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged else { return }
        guard let now = cursorLocation() else {
            CGWarpMouseCursorPosition(point)
            return
        }
        if abs(now.x - point.x) > 1.5 || abs(now.y - point.y) > 1.5 {
            CGWarpMouseCursorPosition(point)
        }
    }

    static func keyEvent(virtualKey: CGKeyCode, keyDown: Bool) -> CGEvent? {
        CGEvent(keyboardEventSource: makeSource(woke: didWake), virtualKey: virtualKey, keyDown: keyDown)
    }

    static func post(_ event: CGEvent) {
        event.post(tap: didWake ? .cgSessionEventTap : .cghidEventTap)
    }

    /// A mouse-down whose mouse-up was lost across sleep sticks the cursor for every app.
    static func releaseStuckButtons() {
        guard let point = cursorLocation() else { return }
        let buttons: [(CGMouseButton, CGEventType)] = [
            (.left, .leftMouseUp),
            (.right, .rightMouseUp),
        ]
        for stateID: CGEventSourceStateID in [.hidSystemState, .combinedSessionState] {
            guard let source = CGEventSource(stateID: stateID) else { continue }
            if stateID == .combinedSessionState {
                source.localEventsSuppressionInterval = 0
            }
            for (button, type) in buttons {
                guard let event = CGEvent(
                    mouseEventSource: source,
                    mouseType: type,
                    mouseCursorPosition: point,
                    mouseButton: button
                ) else { continue }
                event.setIntegerValueField(.mouseEventClickState, value: 0)
                event.post(tap: .cghidEventTap)
                event.post(tap: .cgSessionEventTap)
            }
        }
    }

    static func enableKeepAliveTap() {
        state.lock.lock()
        let port = state.tapPort
        state.lock.unlock()
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private static var didWake: Bool {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.woke
    }

    private static func makeSource(woke: Bool) -> CGEventSource? {
        guard woke else { return CGEventSource(stateID: .hidSystemState) }
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        return source
    }

    private static func installKeepAliveTap() {
        guard Thread.isMainThread else { return }
        state.lock.lock()
        let previousSource = state.tapSource
        state.tapSource = nil
        state.tapPort = nil
        state.lock.unlock()
        if let previousSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), previousSource, .commonModes)
        }

        let mask = CGEventMask(1 << CGEventType.mouseMoved.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: keepAliveTapCallback,
            userInfo: nil
        ) else {
            state.lock.lock()
            let shouldLog = !state.loggedTapFailure
            state.loggedTapFailure = true
            state.lock.unlock()
            if shouldLog {
                log.error("event tap was not created; injection may stay dead until relaunch")
            }
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        state.lock.lock()
        state.tapPort = port
        state.tapSource = source
        state.loggedTapFailure = false
        state.lock.unlock()
    }
}

nonisolated private func keepAliveTapCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        EventPoster.enableKeepAliveTap()
    }
    return Unmanaged.passUnretained(event)
}

nonisolated private final class State: @unchecked Sendable {
    let lock = NSLock()
    var woke = false
    var appKitCursor: CGPoint?
    var tapPort: CFMachPort?
    var tapSource: CFRunLoopSource?
    var loggedTapFailure = false
}
