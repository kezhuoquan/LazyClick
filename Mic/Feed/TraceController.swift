import Darwin
import Foundation

enum TraceController {
    static let path = "/var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg"
    private static let domain = "/Library/Preferences/com.apple.MobileBluetooth.debug"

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
}
