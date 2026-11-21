import Darwin
import Foundation

func micLog(_ message: String) {
    fputs(message + "\n", stderr)
    fflush(stderr)
}

@discardableResult
func runProcess(_ executable: String, _ arguments: [String], output: Pipe? = nil) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    if let output {
        process.standardOutput = output
    } else {
        process.standardOutput = FileHandle.nullDevice
    }
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    } catch {
        return -1
    }
}
