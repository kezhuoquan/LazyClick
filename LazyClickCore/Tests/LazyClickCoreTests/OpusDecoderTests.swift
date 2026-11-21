import Foundation
import Testing

@testable import LazyClickCore

struct OpusDecoderTests {
    @Test func systemDecoderReadsAContinuousRemoteStream() throws {
        let decoder = try #require(OpusDecoder())
        let packets = try fixturePackets()
        let reference = try fixturePCM()
        var decoded: [Int16] = []
        var counts: [Int] = []

        for packet in packets {
            let pcm = try #require(decoder.decode(packet))
            counts.append(pcm.count)
            decoded.append(contentsOf: pcm)
        }

        #expect(counts == [840, 960, 960, 960])
        #expect(decoded.count == reference.count - OpusDecoder.primingSampleCount)
        let expected = reference.dropFirst(OpusDecoder.primingSampleCount)
        let largestDifference = zip(decoded, expected).reduce(0) { result, pair in
            max(result, abs(Int(pair.0) - Int(pair.1)))
        }
        #expect(largestDifference <= 1)

        #expect(decoder.reset())
        #expect(try #require(decoder.decode(packets[0])).count == 840)
    }

    @Test func systemDecoderRejectsEmptyAndUnsupportedPackets() throws {
        let decoder = try #require(OpusDecoder())
        #expect(decoder.decode([]) == nil)
        #expect(decoder.decode([0x00, 0x00]) == nil)
        #expect(decoder.decode([0xB8] + Array(repeating: 0, count: 200)) == nil)
    }

    private func fixturePackets() throws -> [[UInt8]] {
        let url = try #require(Bundle.module.url(forResource: "OpusTone", withExtension: "frames"))
        let data = try Data(contentsOf: url)
        var packets: [[UInt8]] = []
        var offset = 0
        while offset + 4 <= data.count {
            let length =
                Int(data[offset]) << 24
                | Int(data[offset + 1]) << 16
                | Int(data[offset + 2]) << 8
                | Int(data[offset + 3])
            offset += 4
            #expect(length > 0 && offset + length <= data.count)
            guard length > 0 && offset + length <= data.count else { break }
            packets.append(Array(data[offset..<(offset + length)]))
            offset += length
        }
        #expect(offset == data.count)
        return packets
    }

    private func fixturePCM() throws -> [Int16] {
        let url = try #require(Bundle.module.url(forResource: "OpusTone", withExtension: "pcm"))
        let data = try Data(contentsOf: url)
        #expect(data.count.isMultiple(of: 2))
        return (0..<(data.count / 2)).map { index in
            let low = UInt16(data[index * 2])
            let high = UInt16(data[index * 2 + 1])
            return Int16(bitPattern: low | high << 8)
        }
    }
}
