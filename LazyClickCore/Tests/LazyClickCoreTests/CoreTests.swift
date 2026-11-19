import Foundation
import Testing
@testable import LazyClickCore

@Test func oneControlHasOneFunction() {
    var map = BindingMap()
    map.bind(.siri, to: .voiceInput)
    map.bind(.siri, to: .leftClick)
    #expect(map.function(for: .siri) == .leftClick)
    #expect(map.controls(boundTo: .voiceInput).isEmpty)
    #expect(map.controls(boundTo: .leftClick) == [.siri])
}

@Test func severalControlsCanShareAFunction() {
    var map = BindingMap.recommended
    map.bind(.center, to: .leftClick)
    map.bind(.playPause, to: .leftClick)
    #expect(map.controls(boundTo: .leftClick) == [.center, .playPause])
    #expect(map.function(for: .siri) == .voiceInput)
}

@Test func bindingMapRoundTrips() throws {
    var map = BindingMap.recommended
    map.bind(.center, to: .rightClick)
    let data = try JSONEncoder().encode(map)
    let decoded = try JSONDecoder().decode(BindingMap.self, from: data)
    #expect(decoded == map)
}

@Test func unknownBindingKeysAreDropped() throws {
    let json = Data(#"{"siri":"voiceInput","nope":"leftClick","center":"nope"}"#.utf8)
    let map = try JSONDecoder().decode(BindingMap.self, from: json)
    #expect(map == .recommended)
}

@Test func dispatcherSkipsUnboundControlsAndKeepsPhase() {
    let dispatcher = Dispatcher()
    let map = BindingMap.recommended
    let unbound = dispatcher.invocation(for: RemoteEvent(control: .back, phase: .began), map: map)
    #expect(unbound == nil)
    let bound = dispatcher.invocation(for: RemoteEvent(control: .siri, phase: .ended), map: map)
    #expect(bound == Dispatcher.Invocation(function: .voiceInput, phase: .ended))
}

@Test func edgeTrackerCollapsesMirroredReports() {
    var tracker = ButtonEdgeTracker()
    #expect(tracker.edge(control: .siri, pressed: true) == .began)
    #expect(tracker.edge(control: .siri, pressed: true) == nil)
    #expect(tracker.edge(control: .siri, pressed: false) == .ended)
    #expect(tracker.edge(control: .siri, pressed: false) == nil)
    #expect(tracker.edge(control: .siri, pressed: true) == .began)
}

@Test func hidUsageMapCoversTheClickRingAndSiri() {
    #expect(HIDUsageMap.control(for: HIDUsage(page: 0x0C, usage: 0x42)) == .ringUp)
    #expect(HIDUsageMap.control(for: HIDUsage(page: 0x0C, usage: 0x45)) == .ringRight)
    #expect(HIDUsageMap.control(for: HIDUsage(page: 0x07, usage: 0x50)) == .ringLeft)
    #expect(HIDUsageMap.control(for: HIDUsage(page: 0x0C, usage: 0x04)) == .siri)
    #expect(HIDUsageMap.control(for: HIDUsage(page: 0x0C, usage: 0xE2)) == .mute)
    #expect(HIDUsageMap.control(for: HIDUsage(page: 0xFF00, usage: 0x99)) == nil)
}

@Test func remoteIdentityAcceptsA2854AndRejectsOtherVendors() {
    #expect(RemoteIdentity.matches(vendorID: 0x004C, productID: 0x0315, productName: "unknown"))
    #expect(RemoteIdentity.matches(vendorID: 0x004C, productID: 0x1, productName: "Siri Remote"))
    #expect(!RemoteIdentity.matches(vendorID: 0x05AC, productID: 0x0315, productName: "Siri Remote"))
}

@Test func pointerMathInvertsYAndIgnoresDeadzone() {
    let math = PointerMath()
    let origin = PointerSample(x: 0.5, y: 0.5)
    let tiny = math.step(from: origin, to: PointerSample(x: 0.501, y: 0.5))
    #expect(tiny == .ignore)

    let step = math.step(from: origin, to: PointerSample(x: 0.52, y: 0.48))
    guard case .move(let delta) = step else {
        Issue.record("expected a move")
        return
    }
    #expect(delta.dx > 0)
    #expect(delta.dy > 0)
}

@Test func pointerMathResetsOnALiftJump() {
    let math = PointerMath()
    let step = math.step(from: PointerSample(x: 0.1, y: 0.1), to: PointerSample(x: 0.9, y: 0.9))
    #expect(step == .reset)
}

@Test func voiceExtractorReadsAnATTNotification() {
    let opus: [UInt8] = [0xB8, 0x11, 0x22, 0x33]
    var packet: [UInt8] = [0x02, 0x20, 0x0B, 0x00, 0x07, 0x00]
    packet.append(contentsOf: [0x04, 0x00, 0x1B, 0x35, 0x00, 0x2A, 0x00, 0x00, 0x00, UInt8(opus.count)])
    packet.append(contentsOf: opus)
    var extractor = RemoteVoiceExtractor()
    let frames = extractor.ingest(packet)
    #expect(frames == [RemoteVoiceFrame(sequence: 0x2A, packet: opus)])
    #expect(extractor.ingest(packet).isEmpty)
}

@Test func voiceExtractorJoinsASplitNotification() {
    let opus: [UInt8] = [0xB8, 0xAB]
    let whole: [UInt8] = [0x04, 0x00, 0x1B, 0x35, 0x00, 0x01, 0x00, 0x00, 0x00, UInt8(opus.count)] + opus
    var extractor = RemoteVoiceExtractor()
    #expect(extractor.ingest(Array(whole.prefix(6))).isEmpty)
    #expect(extractor.ingest(Array(whole.dropFirst(6))) == [RemoteVoiceFrame(sequence: 1, packet: opus)])
}

@Test func voiceExtractorReadsThisRemoteHandle() {
    let opus: [UInt8] = [0xB8, 0x69, 0xA6]
    let packet: [UInt8] = [0x42, 0x20, 0x5A, 0x00, 0x66, 0x00, 0x04, 0x00, 0x1B, 0x36, 0x00, 0x00, 0x00, 0x02, 0x00, UInt8(opus.count)] + opus
    var extractor = RemoteVoiceExtractor()
    #expect(extractor.ingest(packet) == [RemoteVoiceFrame(sequence: 0x0002_0000, packet: opus)])
}

@Test func voiceExtractorReadsPacketLoggerHex() {
    let line = "2026-07-23 remote 0x0406 RECV 04 00 1b 35 00 07 00 00 00 02 b8 44"
    #expect(RemoteVoiceExtractor.isReceive(line))
    #expect(RemoteVoiceExtractor.hexBytes(in: line) == [
        0x04, 0x00, 0x1B, 0x35, 0x00, 0x07, 0x00, 0x00, 0x00, 0x02, 0xB8, 0x44
    ])
}

@Test func fasterFlicksGainMoreThanSlowMoves() {
    let math = PointerMath(tuning: .standard.withSpeed(1))
    let origin = PointerSample(x: 0.5, y: 0.5)
    guard case .move(let slow) = math.step(from: origin, to: PointerSample(x: 0.512, y: 0.5)),
          case .move(let fast) = math.step(from: origin, to: PointerSample(x: 0.56, y: 0.5)) else {
        Issue.record("expected moves")
        return
    }
    let slowGain = slow.dx / 0.012
    let fastGain = fast.dx / 0.06
    #expect(fastGain > slowGain)
}
