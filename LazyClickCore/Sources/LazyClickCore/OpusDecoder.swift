@preconcurrency import AVFoundation
import Foundation

/// Decodes the remote's 48 kHz, mono, 20 ms Opus packets with the system codec.
/// The system omits Opus priming samples, so the first packet produces 840 samples.
public final class OpusDecoder {
    public static let sampleRate = 48_000
    public static let frameSampleCount = 960
    public static let primingSampleCount = 120

    private let inputFormat: AVAudioFormat
    private let outputFormat: AVAudioFormat
    private var converter: AVAudioConverter

    public init?() {
        var description = AudioStreamBasicDescription(
            mSampleRate: Double(Self.sampleRate),
            mFormatID: kAudioFormatOpus,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(Self.frameSampleCount),
            mBytesPerFrame: 0,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 0,
            mReserved: 0
        )
        guard let inputFormat = AVAudioFormat(streamDescription: &description),
            let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Double(Self.sampleRate),
                channels: 1,
                interleaved: true
            ),
            let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else { return nil }
        self.inputFormat = inputFormat
        self.outputFormat = outputFormat
        self.converter = converter
    }

    public func decode(_ packet: [UInt8]) -> [Int16]? {
        guard !packet.isEmpty, packet.count <= 200, packet[0] == 0xB8 else { return nil }
        let compressed = AVAudioCompressedBuffer(
            format: inputFormat,
            packetCapacity: 1,
            maximumPacketSize: packet.count
        )
        packet.withUnsafeBufferPointer { buffer in
            compressed.data.copyMemory(from: buffer.baseAddress!, byteCount: buffer.count)
        }
        compressed.byteLength = UInt32(packet.count)
        compressed.packetCount = 1
        compressed.packetDescriptions?.pointee = AudioStreamPacketDescription(
            mStartOffset: 0,
            mVariableFramesInPacket: 0,
            mDataByteSize: UInt32(packet.count)
        )

        guard
            let output = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: UInt32(Self.frameSampleCount)
            )
        else { return nil }
        var fed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, status in
            guard !fed else {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return compressed
        }
        guard status == .haveData || status == .inputRanDry,
            output.frameLength > 0,
            let channel = output.int16ChannelData
        else { return nil }
        return Array(UnsafeBufferPointer(start: channel[0], count: Int(output.frameLength)))
    }

    @discardableResult
    public func reset() -> Bool {
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            return false
        }
        self.converter = converter
        return true
    }
}
