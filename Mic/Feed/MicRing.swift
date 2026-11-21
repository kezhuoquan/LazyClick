import CMicRing

final class MicRing {
    private let pointer: UnsafeMutableRawPointer

    init?() {
        guard let pointer = LCMicRingOpen() else { return nil }
        self.pointer = pointer
    }

    func write(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        samples.withUnsafeBufferPointer { buffer in
            LCMicRingWriteSamples(pointer, buffer.baseAddress, UInt32(buffer.count))
        }
    }
}
