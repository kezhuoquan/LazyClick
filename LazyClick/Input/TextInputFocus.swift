import ApplicationServices
import Foundation
import LazyClickCore

/// Reads the focused accessibility element on a button edge, so leaving a text
/// field restores the configured controls without polling or a global keyboard tap.
nonisolated enum TextInputFocus {
    static func isActive() -> Bool {
        guard AXIsProcessTrustedWithOptions(nil) else { return false }
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let element = focused
        else { return false }
        var current = unsafeDowncast(element, to: AXUIElement.self)
        for _ in 0..<12 {
            var role: CFTypeRef?
            if AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &role) == .success,
                let role = role as? String,
                TextInputRole.accepts(role)
            {
                return true
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                let parent
            else { return false }
            current = unsafeDowncast(parent, to: AXUIElement.self)
        }
        return false
    }
}
