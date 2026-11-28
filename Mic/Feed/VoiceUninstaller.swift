import Darwin
import Foundation

/// Stops the voice service and deletes the local Bluetooth captures it enabled.
enum VoiceUninstaller {
    private static let label = "com.kxq.LazyClick.micfeed"
    private static let plist = URL(
        fileURLWithPath: "/Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist")
    private static let support = URL(
        fileURLWithPath: "/Library/Application Support/LazyClick", isDirectory: true)
    private static let driver = URL(
        fileURLWithPath: "/Library/Audio/Plug-Ins/HAL/LazyClickMic.driver", isDirectory: true)

    static func remove() -> Bool {
        guard geteuid() == 0 else {
            micLog("removal requires root")
            return false
        }
        runProcess("/bin/launchctl", ["bootout", "system/\(label)"])
        let manager = FileManager.default
        try? manager.removeItem(at: plist)
        try? manager.removeItem(at: support)
        let hadDriver = manager.fileExists(atPath: driver.path)
        try? manager.removeItem(at: driver)
        TraceController.disableAndErase()
        if hadDriver {
            runProcess("/usr/bin/killall", ["coreaudiod"])
        }
        micLog("removed voice component")
        return true
    }
}
