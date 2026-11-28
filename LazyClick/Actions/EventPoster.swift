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
///
/// Every source permits local hardware events. The default suppression filter
/// on this system is empty, so a posted move or a stuck drag would otherwise
/// swallow physical clicks and the keyboard until restart. Modifier chords
/// post real key-ups with the flag cleared; a flag left on the key-up sticks
/// Command or Control in the shared HID table, and quitting the app does not
/// clear it.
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
        postShortcut(KeyboardShortcut(keyCode: key, modifiers: [.shift]))
    }

    /// Posts the chord as real modifier edges. The last key-up has empty flags
    /// so the shared HID table does not keep Command, Control, Option, or Shift down.
    static func postShortcut(_ shortcut: KeyboardShortcut) {
        let modifiers = chordModifiers(shortcut.modifiers)
        var held = CGEventFlags()
        for modifier in modifiers {
            held.insert(modifier.flag)
            guard let down = keyEvent(virtualKey: modifier.key, keyDown: true) else { continue }
            down.flags = held
            post(down)
        }
        let key = CGKeyCode(shortcut.keyCode)
        if let down = keyEvent(virtualKey: key, keyDown: true),
            let up = keyEvent(virtualKey: key, keyDown: false)
        {
            down.flags = held
            up.flags = held
            post(down)
            post(up)
        }
        for modifier in modifiers.reversed() {
            held.remove(modifier.flag)
            guard let up = keyEvent(virtualKey: modifier.key, keyDown: false) else { continue }
            up.flags = held
            post(up)
        }
    }

    static func keyEvent(virtualKey: CGKeyCode, keyDown: Bool) -> CGEvent? {
        CGEvent(keyboardEventSource: makeSource(woke: didWake), virtualKey: virtualKey, keyDown: keyDown)
    }

    static func post(_ event: CGEvent) {
        event.post(tap: didWake ? .cgSessionEventTap : .cghidEventTap)
    }

    /// A mouse-down or modifier whose matching up was lost sticks clicks and the
    /// keyboard for every app. The HID table outlives this process, so this also
    /// runs at launch and quit, not only across sleep.
    static func releaseStuckButtons() {
        let point = cursorLocation() ?? .zero
        let buttons: [(CGMouseButton, CGEventType)] = [
            (.left, .leftMouseUp),
            (.right, .rightMouseUp),
            (.center, .otherMouseUp),
        ]
        // Left and right variants. Caps Lock is omitted; a key-up would toggle it.
        let modifierKeys: [CGKeyCode] = [55, 54, 56, 60, 58, 61, 59, 62, 63]
        for stateID: CGEventSourceStateID in [.hidSystemState, .combinedSessionState] {
            guard let source = CGEventSource(stateID: stateID) else { continue }
            disarm(source)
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
            for key in modifierKeys {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
                else { continue }
                event.flags = []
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
        let stateID: CGEventSourceStateID = woke ? .combinedSessionState : .hidSystemState
        guard let source = CGEventSource(stateID: stateID) else { return nil }
        disarm(source)
        return source
    }

    /// The process-wide default filter is empty, so the 0.25s interval and a
    /// synthetic drag both drop local clicks and keys. Disarm every source we post.
    private static func disarm(_ source: CGEventSource) {
        source.localEventsSuppressionInterval = 0
        let permit: CGEventFilterMask = [
            .permitLocalMouseEvents,
            .permitLocalKeyboardEvents,
            .permitSystemDefinedEvents,
        ]
        source.setLocalEventsFilterDuringSuppressionState(
            permit, state: .eventSuppressionStateSuppressionInterval)
        source.setLocalEventsFilterDuringSuppressionState(
            permit, state: .eventSuppressionStateRemoteMouseDrag)
    }

    private struct ChordModifier {
        var key: CGKeyCode
        var flag: CGEventFlags
    }

    /// Press order is Control, Option, Shift, Command. Release is the reverse.
    private static func chordModifiers(_ modifiers: KeyboardModifiers) -> [ChordModifier] {
        var keys: [ChordModifier] = []
        if modifiers.contains(.control) { keys.append(ChordModifier(key: 59, flag: .maskControl)) }
        if modifiers.contains(.option) { keys.append(ChordModifier(key: 58, flag: .maskAlternate)) }
        if modifiers.contains(.shift) { keys.append(ChordModifier(key: 56, flag: .maskShift)) }
        if modifiers.contains(.command) { keys.append(ChordModifier(key: 55, flag: .maskCommand)) }
        return keys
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
