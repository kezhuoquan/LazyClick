import AppKit
import ApplicationServices
import Foundation

/// Starts and stops the system dictation input method.
///
/// macOS does not expose a cross-process "start dictation" function. The native
/// on/off is the Edit menu action (`startDictation:` / `stopDictation:`), which is
/// the same feature as pressing Control twice. This presses that menu item in the
/// frontmost app through Accessibility, instead of synthesizing a shortcut.
nonisolated enum SystemDictation {
    enum Failure: Equatable, Error {
        case needsAccessibility
        case needsTextField
        case unavailable
    }

    enum Toggle: Equatable {
        case started
        case stopped
        case failed(Failure)
    }

    /// The settings window is focused, so a shortcut would dictate into this app.
    static var frontmostIsThisApp: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return true }
        return app.processIdentifier == ProcessInfo.processInfo.processIdentifier
    }

    /// Starts dictation. Does nothing if it is already listening.
    static func start() -> Toggle {
        switch visibleCommand() {
        case .failure(let failure):
            return .failed(failure)
        case .success(let match):
            if match.command == .stop { return .started }
            guard AXUIElementPerformAction(match.item, kAXPressAction as CFString) == .success else {
                return .failed(.unavailable)
            }
            return .started
        }
    }

    /// Reads the frontmost app's Edit menu. "停止听写" means dictation is on.
    static func toggle() -> Toggle {
        switch visibleCommand() {
        case .failure(let failure):
            return .failed(failure)
        case .success(let match):
            let result = AXUIElementPerformAction(match.item, kAXPressAction as CFString)
            guard result == .success else { return .failed(.unavailable) }
            return match.command == .stop ? .stopped : .started
        }
    }

    @discardableResult
    static func stop() -> Bool {
        let deadline = Date().addingTimeInterval(1.2)
        repeat {
            switch visibleCommand() {
            case .success(let match) where match.command == .stop:
                if AXUIElementPerformAction(match.item, kAXPressAction as CFString) == .success {
                    return true
                }
            case .success:
                return true
            case .failure:
                break
            }
            if Date() >= deadline { break }
            usleep(40_000)
        } while Date() < deadline
        return false
    }

    private struct Match {
        var item: AXUIElement
        var command: Command
    }

    private static func visibleCommand() -> Result<Match, Failure> {
        guard AXIsProcessTrusted() else { return .failure(.needsAccessibility) }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return .failure(.needsTextField)
        }

        let application = AXUIElementCreateApplication(app.processIdentifier)
        guard let menuBar = elementAttribute(application, kAXMenuBarAttribute) else {
            return .failure(.unavailable)
        }

        var disabled = false
        for menuBarItem in children(of: menuBar) {
            guard let menu = children(of: menuBarItem).first else { continue }
            for item in children(of: menu) {
                guard let title = stringAttribute(item, kAXTitleAttribute),
                      let command = command(for: title) else { continue }
                guard isEnabled(item) else {
                    disabled = true
                    continue
                }
                return .success(Match(item: item, command: command))
            }
        }
        return .failure(disabled ? .needsTextField : .unavailable)
    }

    private enum Command {
        case start
        case stop
    }

    private static func command(for title: String) -> Command? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("语音控制") || trimmed.contains("語音控制") || trimmed.localizedCaseInsensitiveContains("voice control") {
            return nil
        }
        if trimmed.contains("停止听写") || trimmed.contains("停止聽寫") || trimmed.localizedCaseInsensitiveContains("stop dictation") {
            return .stop
        }
        if trimmed.contains("开始听写") || trimmed.contains("開始聽寫") || trimmed.localizedCaseInsensitiveContains("start dictation") {
            return .start
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == CFArrayGetTypeID() else { return [] }
        let array = value as! CFArray
        return (0..<CFArrayGetCount(array)).compactMap { index in
            guard let pointer = CFArrayGetValueAtIndex(array, index) else { return nil }
            return Unmanaged<AXUIElement>.fromOpaque(pointer).takeUnretainedValue()
        }
    }

    private static func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        return (value as! AXUIElement)
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func isEnabled(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value) == .success else { return true }
        return (value as? Bool) ?? true
    }
}
