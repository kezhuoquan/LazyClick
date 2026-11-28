import AppKit
import CoreGraphics
import Foundation
import LazyClickCore
import QuartzCore
import os

nonisolated extension RemoteControl {
    /// System media-key code, when this control is one the OS would otherwise handle.
    var mediaKeyCode: Int? {
        switch self {
        case .volumeUp: 0
        case .volumeDown: 1
        case .mute: 7
        case .playPause: 16
        default: nil
        }
    }

    static func control(forMediaKey code: Int) -> RemoteControl? {
        switch code {
        case 0: .volumeUp
        case 1: .volumeDown
        case 7: .mute
        case 16: .playPause
        default: nil
        }
    }
}

/// Keeps system play, mute, and volume events from firing alongside remote mappings.
///
/// The modifier is claimed on key-down. Other media controls are claimed while it
/// is held, so a chord never also performs the second key's original media function.
/// Possible keyboard events are delayed briefly and replayed if the remote does not
/// claim them. Events posted by LazyClick itself carry a stamp and always pass.
nonisolated final class MediaKeyGate: @unchecked Sendable {
    private let log = Logger(subsystem: "com.kxq.LazyClick", category: "mediakey")
    private let lock = NSLock()
    private var suppression = MediaKeySuppression()
    private var running = false
    private var holdStart: TimeInterval?
    private var pending: [RemoteControl: [CGEvent]] = [:]
    private var tapPort: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var loggedTapFailure = false

    func setModifier(_ control: RemoteControl?) {
        lock.lock()
        suppression.setModifier(control)
        pending.removeAll()
        holdStart = nil
        let shouldTap = running && control != nil
        lock.unlock()
        if shouldTap {
            ensureTap()
        } else if running {
            removeTap()
        }
    }

    func start() {
        lock.lock()
        running = true
        let armed = suppression.modifier != nil
        lock.unlock()
        if armed { ensureTap() }
    }

    func stop() {
        lock.lock()
        running = false
        suppression.reset()
        pending.removeAll()
        holdStart = nil
        lock.unlock()
        removeTap()
    }

    func hidBegan(_ control: RemoteControl) {
        let now = CACurrentMediaTime()
        lock.lock()
        if suppression.hidBegan(control, at: now) {
            pending[control] = nil
        }
        if control == suppression.modifier { holdStart = now }
        lock.unlock()
    }

    /// Ends each claimed control separately so chords survive either release order.
    func hidEnded(_ control: RemoteControl) -> TimeInterval {
        let now = CACurrentMediaTime()
        lock.lock()
        let started = control == suppression.modifier ? holdStart : nil
        if suppression.hidEnded(control, at: now) {
            pending[control] = nil
        }
        if control == suppression.modifier { holdStart = nil }
        lock.unlock()
        guard let started else { return 0 }
        return now - started
    }

    func cancelHold() {
        lock.lock()
        suppression.cancel(at: CACurrentMediaTime())
        pending.removeAll()
        holdStart = nil
        lock.unlock()
    }

    func replay(_ control: RemoteControl) {
        guard let code = control.mediaKeyCode else { return }
        EventPoster.postMediaKey(code, down: true)
        EventPoster.postMediaKey(code, down: false)
    }

    func ensureTap() {
        guard Thread.isMainThread else { return }
        lock.lock()
        let armed = running && suppression.modifier != nil
        let port = tapPort
        lock.unlock()
        guard armed else { return }
        if let port {
            if !CGEvent.tapIsEnabled(tap: port) {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return
        }
        installTap()
    }

    fileprivate func consume(_ event: CGEvent, type: CGEventType) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let port = tapPort
            lock.unlock()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == EventPoster.mediaKeyStamp {
            return false
        }
        guard let keyCode = mediaKeyCode(in: event),
            let control = RemoteControl.control(forMediaKey: keyCode)
        else { return false }
        let decision: MediaKeySuppression.Decision
        lock.lock()
        decision = suppression.consume(control, at: CACurrentMediaTime())
        if case .delay = decision, let copy = event.copy() {
            copy.setIntegerValueField(.eventSourceUserData, value: EventPoster.mediaKeyStamp)
            pending[control, default: []].append(copy)
        }
        lock.unlock()

        switch decision {
        case .pass:
            return false
        case .drop:
            return true
        case .delay(let token):
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.flushPending(token: token)
            }
            return true
        }
    }

    private func flushPending(token: MediaKeySuppression.Token) {
        lock.lock()
        let ready = suppression.shouldReplayPending(token, at: CACurrentMediaTime())
        let events = ready ? pending.removeValue(forKey: token.control) ?? [] : []
        lock.unlock()
        for event in events {
            EventPoster.post(event)
        }
    }

    private func mediaKeyCode(in event: CGEvent) -> Int? {
        guard event.type.rawValue == 14,
            let nsEvent = NSEvent(cgEvent: event),
            nsEvent.type == .systemDefined,
            nsEvent.subtype.rawValue == 8
        else { return nil }
        return (nsEvent.data1 & 0xFFFF_0000) >> 16
    }

    private func installTap() {
        guard Thread.isMainThread else { return }
        removeTap()
        let mask = CGEventMask(1 << 14)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard
            let port = CGEvent.tapCreate(
                tap: .cghidEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: mediaKeyTapCallback,
                userInfo: context
            )
        else {
            lock.lock()
            let shouldLog = !loggedTapFailure
            loggedTapFailure = true
            lock.unlock()
            if shouldLog {
                log.error("media-key tap was not created; remote media mappings may also change volume or playback")
            }
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        lock.lock()
        tapPort = port
        tapSource = source
        loggedTapFailure = false
        lock.unlock()
    }

    private func removeTap() {
        guard Thread.isMainThread else { return }
        lock.lock()
        let source = tapSource
        tapPort = nil
        tapSource = nil
        lock.unlock()
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }
}

nonisolated private func mediaKeyTapCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let gate = Unmanaged<MediaKeyGate>.fromOpaque(userInfo).takeUnretainedValue()
    if gate.consume(event, type: type) { return nil }
    return Unmanaged.passUnretained(event)
}
