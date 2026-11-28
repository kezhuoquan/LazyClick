import AppKit

@MainActor
enum RemoteIcon {
    private static let connected = makeRemote(connected: true)
    private static let disconnected = makeRemote(connected: false)

    static func remote(isConnected: Bool) -> NSImage {
        isConnected ? connected : disconnected
    }

    private static func makeRemote(connected: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let body = NSBezierPath(
                roundedRect: NSRect(x: 5.25, y: 0.75, width: 7.5, height: 16.5), xRadius: 3.2, yRadius: 3.2)
            let touchRing = NSBezierPath(ovalIn: NSRect(x: 7.25, y: 11.25, width: 3.5, height: 3.5))
            let centerButton = NSBezierPath(ovalIn: NSRect(x: 8.25, y: 7.25, width: 1.5, height: 1.5))

            NSColor.white.set()
            if connected {
                body.fill()
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.compositingOperation = .clear
                touchRing.lineWidth = 1.1
                touchRing.stroke()
                centerButton.fill()
                NSGraphicsContext.restoreGraphicsState()
            } else {
                body.lineWidth = 1.35
                body.stroke()
                touchRing.lineWidth = 1.1
                touchRing.stroke()
                centerButton.fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "遥控器"
        return image
    }
}
