import AppKit
import CoreGraphics
import LazyClickCore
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
        let height =
            NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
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
        delta: CGPoint? = nil,
        clickCount: Int64? = nil
    ) {
        let woke = didWake
        guard
            let event = CGEvent(
                mouseEventSource: makeSource(woke: woke),
                mouseType: type,
                mouseCursorPosition: point,
                mouseButton: button
            )
        else { return }
        if let delta {
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.x.rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.y.rounded()))
        }
        if let clickCount {
            event.setIntegerValueField(.mouseEventClickState, value: clickCount)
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

    /// Posts a trackpad-style scroll. `wheel1` is vertical and `wheel2` is horizontal,
    /// both in device direction: positive wheel1 reveals content above.
    /// Scroll phase is 1 began, 2 changed, 4 ended. Momentum phase is 1 begin, 2 continue, 3 end.
    static func postScroll(wheel1: Int32, wheel2: Int32, scrollPhase: Int64, momentumPhase: Int64) {
        let woke = didWake
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: makeSource(woke: woke),
                units: .pixel,
                wheelCount: 2,
                wheel1: wheel1,
                wheel2: wheel2,
                wheel3: 0
            )
        else { return }
        if let location = cursorLocation() {
            event.location = location
        }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: scrollPhase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentumPhase)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(wheel1))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(wheel2))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(wheel1))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(wheel2))
        event.post(tap: woke ? .cgSessionEventTap : .cghidEventTap)
    }

    /// Marker so a media-key tap can ignore events this process just posted.
    static let mediaKeyStamp: Int64 = 0x4C43_4B59

    /// One edge of a system media key (volume, mute, play). `keyCode` is an `NX_KEYTYPE_*`.
    static func postMediaKey(_ keyCode: Int, down: Bool) {
        let data1 = (keyCode << 16) | ((down ? 0x0A : 0x0B) << 8)
        guard
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent
        else { return }
        event.setIntegerValueField(.eventSourceUserData, value: mediaKeyStamp)
        post(event)
    }

    /// Shift plus an arrow, the keyboard gesture that extends a text selection.
    static func postShiftArrow(_ key: CGKeyCode) {
        let shift: CGKeyCode = 56
        guard let shiftDown = keyEvent(virtualKey: shift, keyDown: true),
            let down = keyEvent(virtualKey: key, keyDown: true),
            let up = keyEvent(virtualKey: key, keyDown: false),
            let shiftUp = keyEvent(virtualKey: shift, keyDown: false)
        else { return }
        shiftDown.flags = .maskShift
        down.flags = .maskShift
        up.flags = .maskShift
        post(shiftDown)
        post(down)
        post(up)
        post(shiftUp)
    }

    static func postShortcut(_ shortcut: KeyboardShortcut) {
        guard let down = keyEvent(virtualKey: CGKeyCode(shortcut.keyCode), keyDown: true),
            let up = keyEvent(virtualKey: CGKeyCode(shortcut.keyCode), keyDown: false)
        else { return }
        var flags = CGEventFlags()
        if shortcut.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if shortcut.modifiers.contains(.control) { flags.insert(.maskControl) }
        if shortcut.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if shortcut.modifiers.contains(.shift) { flags.insert(.maskShift) }
        down.flags = flags
        up.flags = flags
        post(down)
        post(up)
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
            (.center, .otherMouseUp),
        ]
        for stateID: CGEventSourceStateID in [.hidSystemState, .combinedSessionState] {
            guard let source = CGEventSource(stateID: stateID) else { continue }
            if stateID == .combinedSessionState {
                source.localEventsSuppressionInterval = 0
            }
            for (button, type) in buttons {
                guard
                    let event = CGEvent(
                        mouseEventSource: source,
                        mouseType: type,
                        mouseCursorPosition: point,
                        mouseButton: button
                    )
                else { continue }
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
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .listenOnly,
                eventsOfInterest: mask,
                callback: keepAliveTapCallback,
                userInfo: nil
            )
        else {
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
