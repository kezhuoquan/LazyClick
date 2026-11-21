import Darwin
import Foundation

/// Installs the driver from the same signed app bundle when running as the embedded root daemon.
enum EmbeddedDriverInstaller {
    private static let destination = URL(
        fileURLWithPath: "/Library/Audio/Plug-Ins/HAL/LazyClickMic.driver")

    @discardableResult
    static func installIfNeeded() -> Bool {
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let source = executable.deletingLastPathComponent().appendingPathComponent(
            "LazyClickMic.driver", isDirectory: true)
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { return true }
        guard geteuid() == 0 else {
            micLog("embedded driver installation requires root")
            return false
        }
        if manager.fileExists(atPath: destination.path),
            manager.contentsEqual(atPath: source.path, andPath: destination.path)
        {
            return true
        }

        let directory = destination.deletingLastPathComponent()
        let staging = directory.appendingPathComponent(
            ".LazyClickMic.driver.\(getpid())", isDirectory: true)
        let backup = directory.appendingPathComponent(
            ".LazyClickMic.driver.previous.\(getpid())", isDirectory: true)
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            try? manager.removeItem(at: staging)
            try? manager.removeItem(at: backup)
            try manager.copyItem(at: source, to: staging)
            try changeOwnershipToRoot(at: staging)
            if manager.fileExists(atPath: destination.path) {
                try manager.moveItem(at: destination, to: backup)
            }
            do {
                try manager.moveItem(at: staging, to: destination)
            } catch {
                if manager.fileExists(atPath: backup.path) {
                    try? manager.moveItem(at: backup, to: destination)
                }
                throw error
            }
            try? manager.removeItem(at: backup)
            micLog("installed LazyClickMic.driver; restarting Core Audio")
            runProcess("/usr/bin/killall", ["coreaudiod"])
            return true
        } catch {
            try? manager.removeItem(at: staging)
            micLog("driver installation failed: \(error.localizedDescription)")
            return false
        }
    }

    private static func changeOwnershipToRoot(at url: URL) throws {
        guard chown(url.path, 0, 0) == 0 else {
            throw POSIXError(.EIO)
        }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
        else { return }
        for case let item as URL in enumerator {
            guard chown(item.path, 0, 0) == 0 else {
                throw POSIXError(.EIO)
            }
        }
    }
}
