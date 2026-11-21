import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import LazyClickCore

/// Text-editing keys, available only while a text input has focus.
nonisolated enum TextInputKeys {
    static func key(for control: RemoteControl) -> CGKeyCode? {
        switch control {
        case .ringLeft: 123
        case .ringRight: 124
        case .ringDown: 125
        case .ringUp: 126
        case .center: 36
        case .back: 51
        default: nil
        }
    }
}

/// Reads the focused accessibility element on a button edge, so leaving a text
/// field restores the controls without polling or a global keyboard tap.
nonisolated enum TextInputFocus {
    static func isActive() -> Bool {
        guard AXIsProcessTrustedWithOptions(nil) else { return false }
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused else { return false }
        var current = unsafeDowncast(element, to: AXUIElement.self)
        for _ in 0..<12 {
            var role: CFTypeRef?
            if AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &role) == .success,
               let role = role as? String,
               TextInputRole.accepts(role) {
                return true
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let parent else { return false }
            current = unsafeDowncast(parent, to: AXUIElement.self)
        }
        return false
    }
}

/// Repeats the editing key while the remote button is held, like a physical keyboard.
@MainActor
final class TextKeyRepeater {
    private var timer: Timer?
    private var key: CGKeyCode?

    func repeatKey(_ key: CGKeyCode) {
        release()
        self.key = key
        post(key)
        timer = Timer.scheduledTimer(withTimeInterval: max(NSEvent.keyRepeatDelay, 0.15), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.startRepeating()
            }
        }
    }

    func release() {
        timer?.invalidate()
        timer = nil
        key = nil
    }

    private func startRepeating() {
        guard let key else { return }
        post(key)
        timer = Timer.scheduledTimer(withTimeInterval: max(NSEvent.keyRepeatInterval, 0.03), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let key = self?.key else { return }
                self?.post(key)
            }
        }
    }

    private func post(_ key: CGKeyCode) {
        guard let down = EventPoster.keyEvent(virtualKey: key, keyDown: true),
              let up = EventPoster.keyEvent(virtualKey: key, keyDown: false) else { return }
        EventPoster.post(down)
        EventPoster.post(up)
    }
}
