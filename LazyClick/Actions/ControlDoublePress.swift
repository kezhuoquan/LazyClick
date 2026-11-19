import CoreGraphics
import Foundation

/// Two Control-key taps, the system dictation gesture "连按两次 Control".
nonisolated enum ControlDoublePress {
    private static let controlKey: CGKeyCode = 59

    static func perform() {
        tap()
        usleep(80_000)
        tap()
    }

    private static func tap() {
        guard let down = EventPoster.keyEvent(virtualKey: controlKey, keyDown: true),
              let up = EventPoster.keyEvent(virtualKey: controlKey, keyDown: false) else { return }
        down.flags = .maskControl
        up.flags = []
        EventPoster.post(down)
        usleep(18_000)
        EventPoster.post(up)
    }
}
