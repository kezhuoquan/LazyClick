import Testing

@testable import LazyClickCore

struct HCITraceParserTests {
    private let opus: [UInt8] = [0xB8, 0x11, 0x22, 0x33]

    @Test func readsAPacketLoggerRecordAcrossReads() {
        var parser = HCITraceParser()
        let record = makeRecord(voice: voicePacket(sequence: 7, payload: opus))
        #expect(parser.ingest(record.prefix(5)) == [])
        #expect(parser.ingest(record.dropFirst(5)) == [opus])
    }

    @Test func joinsASplitACLNotification() {
        var parser = HCITraceParser()
        let voice = voicePacket(sequence: 0x0102, payload: opus)
        let split = voice.index(voice.startIndex, offsetBy: 7)
        let first = makeRecord(acl: makeACL(payload: Array(voice[..<split]), boundary: 2))
        let second = makeRecord(acl: makeACL(payload: Array(voice[split...]), boundary: 1))
        #expect(parser.ingest(first) == [])
        #expect(parser.ingest(second) == [opus])
    }

    @Test func ignoresAHeaderOnlyRecord() {
        var parser = HCITraceParser()
        let emptyRecord: [UInt8] = [0, 0, 0, 8] + Array(repeating: 0, count: 8)
        let validRecord = makeRecord(voice: voicePacket(sequence: 8, payload: opus))
        #expect(parser.ingest(emptyRecord + validRecord) == [opus])
    }

    @Test func resynchronizesAfterInvalidRecordBytes() {
        var parser = HCITraceParser()
        let record = makeRecord(voice: voicePacket(sequence: 9, payload: opus))
        #expect(parser.ingest([0xFF, 0x00, 0x00, 0x00] + record) == [opus])
    }

    @Test func resetDropsAPartialACLNotification() {
        var parser = HCITraceParser()
        let voice = voicePacket(sequence: 1, payload: opus)
        let split = voice.index(voice.startIndex, offsetBy: 7)
        #expect(
            parser.ingest(makeRecord(acl: makeACL(payload: Array(voice[..<split]), boundary: 2))) == [])
        parser.reset()
        #expect(
            parser.ingest(makeRecord(acl: makeACL(payload: Array(voice[split...]), boundary: 1))) == [])
    }

    private func voicePacket(sequence: UInt32, payload: [UInt8]) -> [UInt8] {
        [
            0x04, 0x00, 0x1B, 0x35, 0x00,
            UInt8((sequence >> 24) & 0xFF),
            UInt8((sequence >> 16) & 0xFF),
            UInt8((sequence >> 8) & 0xFF),
            UInt8(sequence & 0xFF),
            UInt8(payload.count),
        ] + payload
    }

    private func makeRecord(voice: [UInt8]) -> [UInt8] {
        makeRecord(acl: makeACL(payload: voice, boundary: 0))
    }

    private func makeACL(payload: [UInt8], boundary: UInt16) -> [UInt8] {
        let handle = boundary << 12
        return [
            0x03,
            UInt8(handle & 0xFF),
            UInt8(handle >> 8),
            UInt8(payload.count & 0xFF),
            UInt8(payload.count >> 8),
        ] + payload
    }

    private func makeRecord(acl: [UInt8]) -> [UInt8] {
        let length = 8 + acl.count
        return [
            UInt8((length >> 24) & 0xFF),
            UInt8((length >> 16) & 0xFF),
            UInt8((length >> 8) & 0xFF),
            UInt8(length & 0xFF),
        ] + Array(repeating: 0, count: 8) + acl
    }
}
