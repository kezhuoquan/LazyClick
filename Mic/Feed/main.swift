import Darwin
import Foundation
import LazyClickCore

final class FeedContext {
    let ring: MicRing
    let pacer: FramePacer
    let processor: VoicePacketProcessor

    init?() {
        guard let ring = MicRing() else { return nil }
        let pacer = FramePacer()
        guard let processor = VoicePacketProcessor(pacer: pacer) else { return nil }
        self.ring = ring
        self.pacer = pacer
        self.processor = processor
    }
}

func runTone(seconds: Double) -> Int32 {
    guard let ring = MicRing() else { return 1 }
    let pacer = FramePacer()
    let chunk = 480
    let target = UInt64(max(seconds, 0.5) * 48_000)
    var produced: UInt64 = 0
    let start = mach_absolute_time()
    while produced < target {
        var block = [Float](repeating: 0, count: chunk)
        for index in 0..<chunk {
            let time = Double(produced + UInt64(index)) / 48_000
            block[index] = Float(0.2 * sin(2 * Double.pi * 440 * time))
        }
        ring.write(block)
        produced += UInt64(chunk)
        let elapsed = Double(produced) / 48_000
        let due = start + pacer.ticks(forSeconds: elapsed)
        pacer.sleep(until: due)
    }
    micLog(String(format: "tone seconds=%.2f", max(seconds, 0.5)))
    return 0
}

func runFile(path: String, context: FeedContext) -> Int32 {
    do {
        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        var parser = HCITraceParser()
        while true {
            let data = try handle.read(upToCount: 4_096) ?? Data()
            if data.isEmpty { break }
            for packet in parser.ingest(data) {
                context.processor.process(packet)
            }
        }
        try? handle.close()
    } catch {
        micLog("\(path): \(error.localizedDescription)")
        return 1
    }
    micLog("file frames=\(context.processor.frameCount)")
    return context.processor.frameCount > 0 ? 0 : 2
}

nonisolated(unsafe) private var traceCleanupSources: [DispatchSourceSignal] = []

private func installTraceCleanupOnStop() {
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)
    for sig in [SIGTERM, SIGINT] {
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
        source.setEventHandler {
            TraceController.disableAndErase()
            Darwin.exit(0)
        }
        source.resume()
        traceCleanupSources.append(source)
    }
}

let arguments = CommandLine.arguments
if arguments.count >= 2 && arguments[1] == "--install-legacy" {
    exit(LegacyInstaller.install() ? 0 : 1)
}
if arguments.count >= 2 && arguments[1] == "--remove" {
    exit(VoiceUninstaller.remove() ? 0 : 1)
}
if arguments.count >= 2 && arguments[1] == "--tone" {
    let seconds = arguments.count >= 3 ? Double(arguments[2]) ?? 3 : 3
    exit(runTone(seconds: seconds))
}

if arguments.count >= 3 && (arguments[1] == "--file" || arguments[1] == "--play") {
    guard let context = FeedContext() else { exit(1) }
    let status = runFile(path: arguments[2], context: context)
    if arguments[1] == "--play" {
        let start = mach_absolute_time()
        micLog("playing")
        while mach_absolute_time() - start < context.pacer.ticks(forSeconds: 4) {
            context.pacer.paceOnce(to: context.ring)
            usleep(4_000)
        }
    }
    exit(status)
}

guard EmbeddedDriverInstaller.installIfNeeded() else { exit(1) }
guard let context = FeedContext() else {
    micLog("cannot create microphone ring or system Opus decoder")
    exit(1)
}
installTraceCleanupOnStop()
TraceFollower(context: context).run()
