import Darwin
import Foundation

enum TraceController {
    static let path = "/var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg"
    private static let domain = "/Library/Preferences/com.apple.MobileBluetooth.debug"
    private static let logDirectories = [
        "/var/root/Library/Logs/Bluetooth",
        "/Library/Logs/Bluetooth",
    ]
    private static let serviceLog = "/var/log/lazyclick-mic.log"

    /// File traces are required while the voice service is running. They stay on this Mac
    /// and are erased when the service stops.
    static func ensureTraces() {
        var first = stat()
        if hidTraceEnabled(), stat(path, &first) == 0 {
            usleep(400_000)
            var second = stat()
            if stat(path, &second) == 0,
                second.st_size > first.st_size
                    || second.st_mtimespec.tv_sec != first.st_mtimespec.tv_sec
                    || second.st_mtimespec.tv_nsec != first.st_mtimespec.tv_nsec
            {
                micLog("hci trace already live")
                return
            }
        }

        micLog("enabling hci file trace; bluetooth will drop briefly")
        let writeStatus = runProcess(
            "/usr/bin/defaults",
            [
                "write", domain, "HCITraces", "-dict",
                "StackDebugEnabled", "-bool", "true",
                "HCILiveTraces", "-bool", "true",
                "HCIFileTraces", "-bool", "true",
                "RawAudioTrace", "-bool", "true",
                "HIDTrace", "-bool", "true",
                "HCISkipAuth", "-bool", "true",
                "enableHIDLogging", "-bool", "true",
            ])
        guard writeStatus == 0 else {
            micLog("defaults write status=\(writeStatus)")
            return
        }
        let restartStatus = runProcess("/usr/bin/killall", ["bluetoothd"])
        micLog("enable status=\(writeStatus), bluetooth restart status=\(restartStatus)")
        for _ in 0..<30 {
            if stat(path, &first) == 0 { return }
            usleep(500_000)
        }
        micLog("hci trace file did not appear")
    }

    private static func hidTraceEnabled() -> Bool {
        let output = Pipe()
        let status = runProcess("/usr/bin/defaults", ["read", domain, "HCITraces"], output: output)
        guard status == 0 else { return false }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self).contains("HIDTrace")
    }

    /// Drops rotated captures and keeps the active file readable only by root.
    static func discardRotatedTraces() {
        guard geteuid() == 0 else { return }
        chmod(serviceLog, 0o600)
        for directory in logDirectories {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { continue }
            for name in names where name.hasSuffix(".pklg") {
                let full = (directory as NSString).appendingPathComponent(name)
                if sameFile(full, path) {
                    chmod(full, 0o600)
                } else {
                    unlink(full)
                }
            }
        }
    }

    /// Turns file traces off and deletes captures already written. Does not restart Bluetooth
    /// when there is nothing to remove.
    static func disableAndErase() {
        guard geteuid() == 0 else {
            micLog("cannot disable hci trace without root")
            return
        }
        let hadPreference = runProcess("/usr/bin/defaults", ["read", domain, "HCITraces"]) == 0
        _ = runProcess("/usr/bin/defaults", ["delete", domain])
        var removed = unlinkIfPresent(serviceLog)
        for directory in logDirectories {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { continue }
            for name in names where name.hasSuffix(".pklg") {
                let full = (directory as NSString).appendingPathComponent(name)
                if unlink(full) == 0 { removed = true }
            }
        }
        guard hadPreference || removed else { return }
        let restartStatus = runProcess("/usr/bin/killall", ["bluetoothd"])
        micLog("disabled hci file trace and removed local logs, bluetooth restart status=\(restartStatus)")
    }

    private static func sameFile(_ lhs: String, _ rhs: String) -> Bool {
        var left = stat()
        var right = stat()
        guard stat(lhs, &left) == 0, stat(rhs, &right) == 0 else { return false }
        return left.st_dev == right.st_dev && left.st_ino == right.st_ino
    }

    private static func unlinkIfPresent(_ path: String) -> Bool {
        guard access(path, F_OK) == 0 else { return false }
        return unlink(path) == 0
    }
}
