import Darwin
import Foundation

final class FramePacer {
    private static let capacity = 256
    private var queued = [[Float]](repeating: [], count: FramePacer.capacity)
    private var writeIndex = 0
    private var readIndex = 0
    private var nextPace: UInt64 = 0
    private let timebase: mach_timebase_info_data_t
    private let ticksPerSecond: Double

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebase = info
        ticksPerSecond = 1e9 * Double(info.denom) / Double(info.numer)
    }

    var isEmpty: Bool {
        readIndex == writeIndex
    }

    func ticks(forSeconds seconds: Double) -> UInt64 {
        UInt64(seconds * ticksPerSecond)
    }

    func enqueue(_ samples: [Float]) {
        let next = (writeIndex + 1) % Self.capacity
        if next == readIndex {
            readIndex = (readIndex + 1) % Self.capacity
        }
        queued[writeIndex] = samples
        writeIndex = next
    }

    func paceOnce(to ring: MicRing) {
        let now = mach_absolute_time()
        if nextPace == 0 { nextPace = now }
        if now + UInt64(ticksPerSecond * 0.001) < nextPace { return }
        guard readIndex != writeIndex else {
            nextPace = now
            return
        }
        let samples = queued[readIndex]
        queued[readIndex] = []
        ring.write(samples)
        readIndex = (readIndex + 1) % Self.capacity
        nextPace += UInt64(ticksPerSecond * Double(samples.count) / 48_000)
        if nextPace + UInt64(ticksPerSecond * 0.25) < now {
            nextPace = now
        }
    }

    func sleep(until tick: UInt64) {
        let now = mach_absolute_time()
        guard tick > now else { return }
        let microseconds = Double(tick - now) * Double(timebase.numer) / Double(timebase.denom) / 1_000
        if microseconds > 0 {
            usleep(useconds_t(min(microseconds, Double(UInt32.max))))
        }
    }
}
