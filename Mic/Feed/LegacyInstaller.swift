import Darwin
import Foundation

/// Installs the embedded components for locally signed builds where SMAppService requires notarization.
enum LegacyInstaller {
    private static let label = "com.kxq.LazyClick.micfeed"
    private static let support = URL(
        fileURLWithPath: "/Library/Application Support/LazyClick", isDirectory: true)
    private static let plist = URL(
        fileURLWithPath: "/Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist")

    static func install() -> Bool {
        guard geteuid() == 0 else {
            micLog("legacy installation requires root")
            return false
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let resources = executable.deletingLastPathComponent()
        let sourceDriver = resources.appendingPathComponent("LazyClickMic.driver", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sourceDriver.path) else {
            micLog("embedded LazyClickMic.driver is missing")
            return false
        }

        runProcess("/bin/launchctl", ["bootout", "system/\(label)"])
        do {
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            let installedFeeder = support.appendingPathComponent("LazyClickMicFeed")
            try replaceItem(at: installedFeeder, with: executable)
            guard chown(installedFeeder.path, 0, 0) == 0 && chmod(installedFeeder.path, 0o755) == 0 else {
                throw POSIXError(.EACCES)
            }

            let launchd: [String: Any] = [
                "Label": label,
                "ProgramArguments": [installedFeeder.path],
                "RunAtLoad": true,
                "KeepAlive": true,
                "StandardOutPath": "/var/log/lazyclick-mic.log",
                "StandardErrorPath": "/var/log/lazyclick-mic.log",
            ]
            let data = try PropertyListSerialization.data(
                fromPropertyList: launchd, format: .xml, options: 0)
            let temporary = plist.deletingLastPathComponent().appendingPathComponent(
                ".\(label).\(getpid()).plist")
            try data.write(to: temporary, options: .atomic)
            guard chown(temporary.path, 0, 0) == 0 && chmod(temporary.path, 0o644) == 0 else {
                throw POSIXError(.EACCES)
            }
            try replaceItem(at: plist, with: temporary, removingSource: true)
        } catch {
            removeTemporaryPlists()
            micLog("legacy installation failed: \(error.localizedDescription)")
            return false
        }
        removeTemporaryPlists()

        guard EmbeddedDriverInstaller.installIfNeeded() else { return false }
        var status = runProcess("/bin/launchctl", ["bootstrap", "system", plist.path])
        if status != 0 {
            micLog("launchctl bootstrap status=\(status)")
            return false
        }
        let enableStatus = runProcess("/bin/launchctl", ["enable", "system/\(label)"])
        guard enableStatus == 0 else {
            micLog("launchctl enable status=\(enableStatus)")
            return false
        }
        status = runProcess("/bin/launchctl", ["kickstart", "-k", "system/\(label)"])
        micLog("legacy feeder installation status=\(status)")
        return status == 0
    }

    private static func removeTemporaryPlists() {
        let directory = plist.deletingLastPathComponent()
        guard
            let items = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)
        else { return }
        for item in items
        where item.lastPathComponent.hasPrefix(".\(label).") && item.pathExtension == "plist" {
            try? FileManager.default.removeItem(at: item)
        }
    }

    private static func replaceItem(
        at destination: URL, with source: URL, removingSource: Bool = false
    ) throws {
        let manager = FileManager.default
        let backup = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).previous.\(getpid())")
        try? manager.removeItem(at: backup)
        let hadDestination = manager.fileExists(atPath: destination.path)
        if hadDestination {
            try manager.moveItem(at: destination, to: backup)
        }
        do {
            if removingSource {
                try manager.moveItem(at: source, to: destination)
            } else {
                try manager.copyItem(at: source, to: destination)
            }
            if hadDestination { try? manager.removeItem(at: backup) }
        } catch {
            if hadDestination { try? manager.moveItem(at: backup, to: destination) }
            throw error
        }
    }
}
