import Darwin
import Foundation
import LazyClickCore

struct OpusLibrary {
    let decode: @convention(c) (
        OpaquePointer,
        UnsafePointer<UInt8>?,
        Int32,
        UnsafeMutablePointer<Int16>,
        Int32,
        Int32
    ) -> Int32
    let decoder: OpaquePointer

    static func open() -> OpusLibrary? {
        let candidates = [
            "/opt/homebrew/lib/libopus.dylib",
            "/usr/local/lib/libopus.dylib"
        ]
        guard let handle = candidates.lazy.compactMap({ dlopen($0, RTLD_NOW) }).first,
              let createSymbol = dlsym(handle, "opus_decoder_create"),
              let decodeSymbol = dlsym(handle, "opus_decode") else { return nil }
        let create = unsafeBitCast(
            createSymbol,
            to: (@convention(c) (Int32, Int32, UnsafeMutablePointer<Int32>) -> OpaquePointer?).self
        )
        var error: Int32 = 0
        guard let decoder = create(48_000, 1, &error), error == 0 else { return nil }
        return OpusLibrary(
            decode: unsafeBitCast(decodeSymbol, to: OpusLibrary.Decode.self),
            decoder: decoder
        )
    }

    func pcm(for packet: [UInt8]) -> [Int16]? {
        var output = [Int16](repeating: 0, count: 960)
        let count = packet.withUnsafeBufferPointer { buffer in
            decode(decoder, buffer.baseAddress, Int32(buffer.count), &output, 960, 0)
        }
        guard count > 0 else { return nil }
        return Array(output.prefix(Int(count)))
    }

    private typealias Decode = @convention(c) (
        OpaquePointer,
        UnsafePointer<UInt8>?,
        Int32,
        UnsafeMutablePointer<Int16>,
        Int32,
        Int32
    ) -> Int32
}

func writeWAV(_ samples: [Int16], to url: URL) throws {
    let dataSize = samples.count * 2
    var bytes = Data()
    func text(_ value: String) { bytes.append(contentsOf: value.utf8) }
    func u32(_ value: UInt32) {
        var little = value.littleEndian
        bytes.append(Data(bytes: &little, count: 4))
    }
    func u16(_ value: UInt16) {
        var little = value.littleEndian
        bytes.append(Data(bytes: &little, count: 2))
    }
    text("RIFF")
    u32(UInt32(36 + dataSize))
    text("WAVE")
    text("fmt ")
    u32(16)
    u16(1)
    u16(1)
    u32(48_000)
    u32(96_000)
    u16(2)
    u16(16)
    text("data")
    u32(UInt32(dataSize))
    for sample in samples {
        var little = sample.littleEndian
        bytes.append(Data(bytes: &little, count: 2))
    }
    try bytes.write(to: url)
}

let arguments = CommandLine.arguments
let outputURL: URL
if let flag = arguments.firstIndex(of: "--output"), arguments.count > flag + 1 {
    outputURL = URL(fileURLWithPath: arguments[flag + 1])
} else {
    outputURL = URL(fileURLWithPath: "remote-voice.wav", isDirectory: false)
}

guard let library = OpusLibrary.open() else {
    fputs("找不到 libopus。先执行 brew install opus\n", stderr)
    exit(1)
}

var extractor = RemoteVoiceExtractor()
var samples: [Int16] = []
var frames = 0
var failed = 0
while let line = readLine(strippingNewline: true) {
    let lowered = line.lowercased()
    guard RemoteVoiceExtractor.isReceive(line)
        || lowered.contains("1b 35 00")
        || lowered.contains("1b 36 00") else { continue }
    for frame in extractor.ingest(RemoteVoiceExtractor.hexBytes(in: line)) {
        if let pcm = library.pcm(for: frame.packet) {
            samples.append(contentsOf: pcm)
            frames += 1
        } else {
            failed += 1
        }
    }
}

try writeWAV(samples, to: outputURL)
let seconds = Double(samples.count) / 48_000
fputs(
    String(format: "frames=%d failed=%d seconds=%.2f wav=%@\n", frames, failed, seconds, outputURL.path),
    stderr
)
exit(frames == 0 ? 2 : 0)
