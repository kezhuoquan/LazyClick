/// Extracts A2854 Opus packets from PacketLogger's binary HCI stream.
public struct HCITraceParser: Sendable {
    private static let pendingLimit = 65_536
    private static let assemblyLimit = 512

    private var pending: [UInt8] = []
    private var assembly: [UInt8] = []
    private var awaitingContinuation = false

    public init() {}

    public mutating func ingest(_ bytes: some Sequence<UInt8>) -> [[UInt8]] {
        let incoming = Array(bytes)
        guard !incoming.isEmpty else { return [] }
        if pending.count + incoming.count > Self.pendingLimit {
            pending.removeAll(keepingCapacity: true)
        }
        pending.append(contentsOf: incoming)

        var packets: [[UInt8]] = []
        var cursor = 0
        while cursor + 12 <= pending.count {
            let length = Self.readBE32(pending, at: cursor)
            guard length >= 8 && length <= 65_535 else {
                cursor += 1
                continue
            }
            let total = 4 + length
            guard cursor + total <= pending.count else { break }
            if length > 8 && pending[cursor + 12] == 0x03 {
                let acl = pending[(cursor + 12)..<(cursor + total)]
                packets.append(contentsOf: ingestACL(acl))
            }
            cursor += total
        }
        if cursor > 0 {
            pending.removeFirst(cursor)
        }
        return packets
    }

    public mutating func reset() {
        pending.removeAll(keepingCapacity: false)
        resetAssembly()
    }

    public mutating func resetAssembly() {
        assembly.removeAll(keepingCapacity: false)
        awaitingContinuation = false
    }

    private mutating func ingestACL(_ packet: ArraySlice<UInt8>) -> [[UInt8]] {
        guard packet.count >= 5 else { return [] }
        let bytes = Array(packet)
        let handle = UInt16(bytes[1]) | UInt16(bytes[2]) << 8
        let declaredLength = Int(bytes[3]) | Int(bytes[4]) << 8
        let dataLength = min(declaredLength, bytes.count - 5)
        let data = Array(bytes[5..<(5 + dataLength)])
        let boundary = (handle >> 12) & 0x3

        if boundary == 1 && awaitingContinuation {
            if assembly.count + data.count < Self.assemblyLimit {
                assembly.append(contentsOf: data)
                if let frame = Self.voicePacket(in: assembly) {
                    awaitingContinuation = false
                    return [frame]
                }
            }
            awaitingContinuation = false
            return []
        }

        guard data.count < Self.assemblyLimit else { return [] }
        assembly = data
        if let frame = Self.voicePacket(in: assembly) {
            awaitingContinuation = false
            return [frame]
        }
        awaitingContinuation = boundary == 2
        return []
    }

    private static func voicePacket(in bytes: [UInt8]) -> [UInt8]? {
        guard let signature = voiceSignatureStart(in: bytes) else { return nil }
        let value = signature + 5
        guard value + 5 <= bytes.count else { return nil }
        let length = Int(bytes[value + 4])
        let start = value + 5
        guard length > 0 && length <= 200 && start + length <= bytes.count,
            bytes[start] == 0xB8
        else { return nil }
        return Array(bytes[start..<(start + length)])
    }

    private static func voiceSignatureStart(in bytes: [UInt8]) -> Int? {
        guard bytes.count >= 5 else { return nil }
        for index in 0...(bytes.count - 5) {
            if bytes[index] == 0x04,
                bytes[index + 1] == 0x00,
                bytes[index + 2] == 0x1B,
                bytes[index + 3] == 0x35 || bytes[index + 3] == 0x36,
                bytes[index + 4] == 0x00
            {
                return index
            }
        }
        return nil
    }

    private static func readBE32(_ bytes: [UInt8], at index: Int) -> Int {
        Int(bytes[index]) << 24
            | Int(bytes[index + 1]) << 16
            | Int(bytes[index + 2]) << 8
            | Int(bytes[index + 3])
    }
}
