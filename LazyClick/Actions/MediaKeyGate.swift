import AppKit
import CoreGraphics
import Foundation
import LazyClickCore
import os
import QuartzCore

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

/// Keeps play, mute, and volume from firing while they are held as the drag modifier.
///
/// The system emits those functions on key-down, before a hold can be recognized,
/// so matching events are swallowed immediately. A quick tap is replayed on release.
/// A keyboard key of the same kind is replayed if the remote does not claim it.
nonisolated final class MediaKeyGate: @unchecked Sendable {
    private let log = Logger(subsystem: "com.kxq.LazyClick", category: "mediakey")
    private let lock = NSLock()
    private var modifier: RemoteControl?
    private var running = false
    private var claimed = false
    private var holdStart: TimeInterval?
    private var discardUntil = 0.0
    private var generation = 0
    private var pending: [CGEvent] = []
    private var tapPort: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var loggedTapFailure = false

    func setModifier(_ control: RemoteControl?) {
        lock.lock()
        modifier = control
        generation += 1
        pending.removeAll()
        claimed = false
        holdStart = nil
        let shouldTap = running && control?.mediaKeyCode != nil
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
        let armed = modifier?.mediaKeyCode != nil
        lock.unlock()
        if armed { ensureTap() }
    }

    func stop() {
        lock.lock()
        running = false
        generation += 1
        pending.removeAll()
        claimed = false
        holdStart = nil
        lock.unlock()
        removeTap()
    }

    func hidBegan(_ control: RemoteControl) {
        guard control.mediaKeyCode != nil else { return }
        lock.lock()
        guard control == modifier else {
            lock.unlock()
            return
        }
        generation += 1
        pending.removeAll()
        claimed = true
        holdStart = CACurrentMediaTime()
        lock.unlock()
    }

    /// Ends the hold and returns how long it lasted. Late system repeats are discarded either way.
    func hidEnded(_ control: RemoteControl) -> TimeInterval {
        lock.lock()
        let started = holdStart
        let matches = control == modifier && control.mediaKeyCode != nil
        generation += 1
        pending.removeAll()
        claimed = false
        holdStart = nil
        discardUntil = CACurrentMediaTime() + 0.12
        lock.unlock()
        guard matches, let started else { return 0 }
        return CACurrentMediaTime() - started
    }

    func cancelHold() {
        lock.lock()
        generation += 1
        pending.removeAll()
        claimed = false
        holdStart = nil
        discardUntil = CACurrentMediaTime() + 0.12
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
        let armed = running && modifier?.mediaKeyCode != nil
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
        guard let keyCode = mediaKeyCode(in: event) else { return false }
        lock.lock()
        let matches = RemoteControl.control(forMediaKey: keyCode) == modifier
        let drop = matches && (claimed || CACurrentMediaTime() < discardUntil)
        var token = generation
        if matches, !drop, let copy = event.copy() {
            copy.setIntegerValueField(.eventSourceUserData, value: EventPoster.mediaKeyStamp)
            generation += 1
            token = generation
            pending.append(copy)
        }
        lock.unlock()
        guard matches else { return false }
        if !drop {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.flushPending(token: token)
            }
        }
        return true
    }

    private func flushPending(token: Int) {
        lock.lock()
        let ready = token == generation && !claimed && CACurrentMediaTime() >= discardUntil
        let events = ready ? pending : []
        if ready { pending.removeAll() }
        lock.unlock()
        for event in events {
            EventPoster.post(event)
        }
    }

    private func mediaKeyCode(in event: CGEvent) -> Int? {
        guard event.type.rawValue == 14,
              let nsEvent = NSEvent(cgEvent: event),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8 else { return nil }
        return (nsEvent.data1 & 0xFFFF0000) >> 16
    }

    private func installTap() {
        guard Thread.isMainThread else { return }
        removeTap()
        let mask = CGEventMask(1 << 14)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mediaKeyTapCallback,
            userInfo: context
        ) else {
            lock.lock()
            let shouldLog = !loggedTapFailure
            loggedTapFailure = true
            lock.unlock()
            if shouldLog {
                log.error("media-key tap was not created; a long press may still change volume or playback")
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
