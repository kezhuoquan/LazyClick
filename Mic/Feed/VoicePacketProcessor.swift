import Foundation
import LazyClickCore

final class VoicePacketProcessor {
    private let decoder: OpusDecoder
    private let pacer: FramePacer
    private var lastPacket: [UInt8]?
    private(set) var frameCount = 0

    init?(pacer: FramePacer) {
        guard let decoder = OpusDecoder() else { return nil }
        self.decoder = decoder
        self.pacer = pacer
    }

    func process(_ packet: [UInt8]) {
        guard !packet.isEmpty && packet.count <= 200, packet != lastPacket else { return }
        lastPacket = packet
        guard let pcm = decoder.decode(packet) else { return }
        let samples = pcm.map { Float($0) / 32_768 }
        pacer.enqueue(samples)
        frameCount += 1
        if frameCount == 1 || frameCount.isMultiple(of: 50) {
            micLog("voice frames=\(frameCount)")
        }
    }
}
