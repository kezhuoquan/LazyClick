import AppKit
import ApplicationServices
import CoreGraphics
import IOKit.hidsystem

enum Permissions {
    static var accessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    /// Re-reads the trust token. Sleep can leave the checkbox on while posting is ignored.
    static func refreshTrust() {
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        _ = CGPreflightPostEventAccess()
    }

    static func promptAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func promptInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    static func openSettingsPane(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    static func openBluetooth() {
        openSettingsPane("x-apple.systempreferences:com.apple.BluetoothSettings")
    }
}
