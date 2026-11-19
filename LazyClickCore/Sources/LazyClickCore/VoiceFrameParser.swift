import Foundation

/// One Opus frame sniffed from the remote's Bluetooth voice notification.
public struct RemoteVoiceFrame: Equatable, Sendable {
    public var sequence: UInt32
    public var packet: [UInt8]

    public init(sequence: UInt32, packet: [UInt8]) {
        self.sequence = sequence
        self.packet = packet
    }
}

/// Pulls A2854 voice frames out of PacketLogger HCI bytes.
///
/// A frame is an ATT Handle Value Notification, opcode 0x1B, on the voice
/// report handle (0x0036 on this remote, 0x0035 on some others), carried in
/// L2CAP channel 0x0004. The value is a 4-byte header, a length, then an Opus
/// packet whose first byte is 0xB8.
public struct RemoteVoiceExtractor: Sendable {
    private var pending: [UInt8] = []
    private var lastEmitted: RemoteVoiceFrame?

    public init() {}

    public mutating func ingest(_ bytes: [UInt8]) -> [RemoteVoiceFrame] {
        guard !bytes.isEmpty else { return [] }
        pending.append(contentsOf: bytes)
        var frames: [RemoteVoiceFrame] = []
        while let next = nextFrame() {
            // The 4-byte header restarts on every hold, so it is not a session-wide id.
            // Drop only an immediate repeat, which is how a double-logged HCI packet looks.
            if lastEmitted != next {
                frames.append(next)
                lastEmitted = next
            }
        }
        if pending.count > 8_192 {
            pending.removeFirst(pending.count - 128)
        }
        return frames
    }

    /// PacketLogger `-f nhdr` puts a hex dump at the end of each line.
    public static func hexBytes(in line: String) -> [UInt8] {
        let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        var hexTokens: [Substring] = []
        for token in tokens.reversed() {
            if token.count == 2, token.allSatisfy(isHex) {
                hexTokens.append(token)
            } else if !hexTokens.isEmpty {
                break
            }
        }
        return hexTokens.reversed().compactMap { token in
            let characters = Array(token)
            guard characters.count == 2,
                  let high = hexValue(characters[0]),
                  let low = hexValue(characters[1]) else { return nil }
            return high << 4 | low
        }
    }

    public static func isReceive(_ line: String) -> Bool {
        line.contains("RECV")
    }

    private mutating func nextFrame() -> RemoteVoiceFrame? {
        guard let start = voiceSignatureStart(in: pending) else {
            if pending.count > 5 {
                pending.removeFirst(pending.count - 4)
            }
            return nil
        }
        let value = start + 5
        guard pending.count >= value + 5 else { return nil }
        let length = Int(pending[value + 4])
        guard length > 0, length <= 200 else {
            pending.removeFirst(start + 1)
            return nextFrame()
        }
        let packetStart = value + 5
        guard pending.count >= packetStart + length else { return nil }
        guard pending[packetStart] == 0xB8 else {
            pending.removeFirst(start + 1)
            return nextFrame()
        }
        let sequence = UInt32(pending[value])
            | UInt32(pending[value + 1]) << 8
            | UInt32(pending[value + 2]) << 16
            | UInt32(pending[value + 3]) << 24
        let packet = Array(pending[packetStart..<(packetStart + length)])
        pending.removeFirst(packetStart + length)
        return RemoteVoiceFrame(sequence: sequence, packet: packet)
    }

    /// L2CAP CID 0x0004, ATT notification 0x1B, voice-report handle 0x0035 or 0x0036.
    private func voiceSignatureStart(in haystack: [UInt8]) -> Int? {
        guard haystack.count >= 5 else { return nil }
        let last = haystack.count - 5
        for index in 0...last {
            guard haystack[index] == 0x04,
                  haystack[index + 1] == 0x00,
                  haystack[index + 2] == 0x1B,
                  haystack[index + 3] == 0x35 || haystack[index + 3] == 0x36,
                  haystack[index + 4] == 0x00 else { continue }
            return index
        }
        return nil
    }

    private static func isHex(_ character: Character) -> Bool {
        character.isHexDigit
    }

    private static func hexValue(_ character: Character) -> UInt8? {
        switch character {
        case "0"..."9": UInt8(character.asciiValue! - 48)
        case "A"..."F": UInt8(character.asciiValue! - 65 + 10)
        case "a"..."f": UInt8(character.asciiValue! - 97 + 10)
        default: nil
        }
    }
}
