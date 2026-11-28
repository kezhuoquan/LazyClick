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

@Test func remoteIdentityLabelNeverUsesTheDeviceName() {
    #expect(RemoteIdentity.displayName(productID: 0x0315) == "Siri Remote (A2854)")
    #expect(RemoteIdentity.displayName(productID: 0x0266) == "Siri Remote")
    #expect(RemoteIdentity.displayName(productID: nil) == "Siri Remote")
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
    let packet: [UInt8] =
        [0x42, 0x20, 0x5A, 0x00, 0x66, 0x00, 0x04, 0x00, 0x1B, 0x36, 0x00, 0x00, 0x00, 0x02, 0x00, UInt8(opus.count)]
        + opus
    var extractor = RemoteVoiceExtractor()
    #expect(extractor.ingest(packet) == [RemoteVoiceFrame(sequence: 0x0002_0000, packet: opus)])
}

@Test func voiceExtractorReadsPacketLoggerHex() {
    let line = "2026-07-23 remote 0x0406 RECV 04 00 1b 35 00 07 00 00 00 02 b8 44"
    #expect(RemoteVoiceExtractor.isReceive(line))
    #expect(
        RemoteVoiceExtractor.hexBytes(in: line) == [
            0x04, 0x00, 0x1B, 0x35, 0x00, 0x07, 0x00, 0x00, 0x00, 0x02, 0xB8, 0x44,
        ])
}

@Test func fasterFlicksGainMoreThanSlowMoves() {
    let math = PointerMath(tuning: .standard.withSpeed(1))
    let origin = PointerSample(x: 0.5, y: 0.5)
    guard case .move(let slow) = math.step(from: origin, to: PointerSample(x: 0.512, y: 0.5)),
        case .move(let fast) = math.step(from: origin, to: PointerSample(x: 0.56, y: 0.5))
    else {
        Issue.record("expected moves")
        return
    }
    let slowGain = slow.dx / 0.012
    let fastGain = fast.dx / 0.06
    #expect(fastGain > slowGain)
}

@Test func aMediaModifierHoldSuppressesItsOwnFunction() {
    #expect(!ModifierHold.suppressesOwnFunction(duration: 0.1, dragEngaged: false))
    #expect(ModifierHold.suppressesOwnFunction(duration: 0.4, dragEngaged: false))
    #expect(ModifierHold.suppressesOwnFunction(duration: 0.05, dragEngaged: true))
}

@Test func onlyTextEditingRolesTakeOverTheRemoteKeys() {
    #expect(TextInputRole.accepts("AXTextField"))
    #expect(TextInputRole.accepts("AXTextArea"))
    #expect(TextInputRole.accepts("AXComboBox"))
    #expect(TextInputRole.accepts("AXSearchField"))
    #expect(!TextInputRole.accepts("AXButton"))
    #expect(!TextInputRole.accepts("AXWindow"))
    #expect(!TextInputRole.accepts(nil))
}

@Test func fingerUpIsPositiveWheelAndFingerRightIsNegative() {
    let units = ScrollWheel.deviceUnits(fingerDX: 12, fingerDY: 5)
    #expect(units.wheel1 == 5)
    #expect(units.wheel2 == -12)
}

@Test func aSlideMovesThePointerAndDoesNotScroll() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.ingest(contact(0.50, 0.50, 1)).isEmpty)
    let effects = gesture.ingest(contact(0.56, 0.44, 1.05))
    let delta = pointerDelta(in: effects)
    #expect(delta?.dx ?? 0 > 0)
    #expect(delta?.dy ?? 0 > 0)
    #expect(scrolls(in: effects).isEmpty)
    #expect(drags(in: effects).isEmpty)
}

@Test func aSmallTapDoesNotMoveThePointer() {
    var gesture = TouchGesture()
    #expect(gesture.ingest(contact(0.50, 0.50, 1)).isEmpty)
    #expect(gesture.ingest(contact(0.51, 0.51, 1.05)).isEmpty)
    #expect(gesture.ingest(.lifted(1.12)).isEmpty)
}

@Test func aTapClicksOnlyAfterTheDoubleTapWindow() {
    var gesture = TouchGesture()
    #expect(gesture.ingest(contact(0.50, 0.50, 1)).isEmpty)
    #expect(gesture.ingest(.lifted(1.08)).isEmpty)
    #expect(gesture.tick(at: 1.08 + GestureTuning.standard.doubleTapGap).isEmpty)
    #expect(gesture.tick(at: 1.08 + GestureTuning.standard.doubleTapGap + 0.01) == [.click])
    #expect(!gesture.hasDeferredClick)
}

@Test func doubleTapThenSlideScrollsOnTheDominantAxis() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.ingest(contact(0.40, 0.40, 5)).isEmpty)
    #expect(gesture.ingest(.lifted(5.08)).isEmpty)
    #expect(gesture.ingest(contact(0.41, 0.41, 5.16)).isEmpty)
    let effects = gesture.ingest(contact(0.42, 0.50, 5.24))
    let stroke = scrolls(in: effects).first
    #expect(stroke?.phase == .began)
    #expect(stroke?.dx == 0)
    #expect(stroke?.dy ?? 0 > 0)
    #expect(pointerDelta(in: effects) == nil)

    let sideways = gesture.ingest(contact(0.70, 0.52, 5.32))
    #expect(!scrolls(in: sideways).isEmpty)
    #expect(scrolls(in: sideways).allSatisfy { $0.dx == 0 && $0.phase == .changed })
}

@Test func doubleTapThenHorizontalSlideLocksHorizontal() {
    var gesture = TouchGesture()
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    #expect(gesture.ingest(.lifted(1.08)).isEmpty)
    #expect(gesture.ingest(contact(0.41, 0.40, 1.16)).isEmpty)
    let effects = gesture.ingest(contact(0.52, 0.41, 1.24))
    let stroke = scrolls(in: effects).first
    #expect(stroke?.phase == .began)
    #expect(stroke?.dy == 0)
    #expect(stroke?.dx ?? 0 > 0)
}

@Test func aDoubleTapWithoutASlideDoubleClicks() {
    var gesture = TouchGesture()
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    #expect(gesture.ingest(.lifted(1.08)).isEmpty)
    #expect(gesture.ingest(contact(0.42, 0.41, 1.18)).isEmpty)
    #expect(gesture.ingest(.lifted(1.26)) == [.doubleClick])
    #expect(gesture.tick(at: 1.26 + GestureTuning.standard.doubleTapGap + 0.05).isEmpty)
}

@Test func aLateSecondTouchMovesThePointerInsteadOfScrolling() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    #expect(gesture.ingest(.lifted(1.08)).isEmpty)
    #expect(gesture.ingest(contact(0.40, 0.40, 1.80)) == [.click])
    let effects = gesture.ingest(contact(0.50, 0.40, 1.90))
    #expect(pointerDelta(in: effects) != nil)
    #expect(scrolls(in: effects).isEmpty)
}

@Test func modifierPlusSlideDragsAndHoldsTheButtonUntilRelease() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.setModifierDown(true, at: 1).isEmpty)
    #expect(gesture.ingest(contact(0.50, 0.50, 1)).isEmpty)
    let began = gesture.ingest(contact(0.58, 0.50, 1.06))
    #expect(drags(in: began).map(\.phase) == [.began, .changed])
    #expect(drags(in: began).last?.delta.dx ?? 0 > 0)
    #expect(pointerDelta(in: began) == nil)

    let ended = gesture.setModifierDown(false, at: 1.12)
    #expect(drags(in: ended).map(\.phase) == [.ended])
    #expect(gesture.ingest(contact(0.80, 0.50, 1.20)).isEmpty)

    #expect(gesture.ingest(.lifted(1.30)).isEmpty)
    #expect(gesture.ingest(contact(0.20, 0.20, 2)).isEmpty)
    let resumed = gesture.ingest(contact(0.30, 0.20, 2.06))
    #expect(pointerDelta(in: resumed) != nil)
}

@Test func dragSensitivityIsIndependentOfPointerSpeed() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(0.4))
    gesture.setDragSensitivity(2.8)
    #expect(gesture.setModifierDown(true, at: 1).isEmpty)
    #expect(gesture.ingest(contact(0.50, 0.50, 1)).isEmpty)
    let effects = gesture.ingest(contact(0.58, 0.50, 1.06))
    #expect(drags(in: effects).last?.delta.dx ?? 0 > 45)
}

@Test func liftingWhileTheModifierIsHeldContinuesTheSameDrag() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.setModifierDown(true, at: 1).isEmpty)
    #expect(gesture.ingest(contact(0.50, 0.50, 1)).isEmpty)
    _ = gesture.ingest(contact(0.58, 0.50, 1.06))
    #expect(gesture.ingest(.lifted(1.12)).isEmpty)

    #expect(gesture.ingest(contact(0.20, 0.20, 1.20)).isEmpty)
    let continued = gesture.ingest(contact(0.32, 0.20, 1.28))
    #expect(drags(in: continued).map(\.phase) == [.changed])
    #expect(drags(in: continued).last?.delta.dx ?? 0 > 0)

    let ended = gesture.setModifierDown(false, at: 1.40)
    #expect(drags(in: ended).map(\.phase) == [.ended])
}

@Test func aPhysicalButtonLocksThePointerUntilTheFingerLifts() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    let moved = gesture.ingest(contact(0.50, 0.40, 1.05))
    #expect(pointerDelta(in: moved) != nil)

    #expect(gesture.setSurfaceLocked(true, at: 1.08).isEmpty)
    #expect(gesture.ingest(contact(0.70, 0.40, 1.12)).isEmpty)
    #expect(gesture.setSurfaceLocked(false, at: 1.16).isEmpty)
    #expect(gesture.ingest(contact(0.90, 0.40, 1.20)).isEmpty)

    #expect(gesture.ingest(.lifted(1.24)).isEmpty)
    #expect(gesture.ingest(contact(0.20, 0.20, 1.40)).isEmpty)
    let resumed = gesture.ingest(contact(0.30, 0.20, 1.46))
    #expect(pointerDelta(in: resumed) != nil)
    #expect(scrolls(in: resumed).isEmpty)
}

@Test func anExtraFingerDoesNotArmAScroll() {
    var gesture = TouchGesture(pointer: .standard.withSpeed(1))
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    #expect(gesture.ingest(.interrupted(1.04)).isEmpty)
    #expect(gesture.ingest(.lifted(1.08)).isEmpty)
    #expect(gesture.ingest(contact(0.41, 0.41, 1.16)).isEmpty)
    let effects = gesture.ingest(contact(0.41, 0.55, 1.24))
    #expect(scrolls(in: effects).isEmpty)
    #expect(pointerDelta(in: effects) != nil)
}

@Test func aFlickCoastsAndThenStops() {
    var tuning = GestureTuning.standard
    tuning.inertiaStart = 20
    tuning.inertiaDecay = 8
    tuning.inertiaStop = 30
    tuning.scrollScale = 2000
    var gesture = TouchGesture(tuning: tuning)
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    #expect(gesture.ingest(.lifted(1.06)).isEmpty)
    #expect(gesture.ingest(contact(0.40, 0.40, 1.12)).isEmpty)
    _ = gesture.ingest(contact(0.40, 0.55, 1.16))
    let ended = gesture.ingest(.lifted(1.18))
    #expect(scrolls(in: ended).map(\.phase) == [.ended])
    #expect(gesture.hasMomentum)

    var sawMomentum = false
    var sawEnd = false
    var time = 1.18
    for _ in 0..<80 {
        time += 0.016
        let tick = scrolls(in: gesture.tick(at: time))
        if tick.contains(where: { $0.phase == .momentum }) { sawMomentum = true }
        if tick.contains(where: { $0.phase == .momentumEnded }) {
            sawEnd = true
            break
        }
    }
    #expect(sawMomentum)
    #expect(sawEnd)
    #expect(!gesture.hasMomentum)
}

@Test func lockingDuringAScrollCancelsItWithoutCoasting() {
    var gesture = TouchGesture()
    #expect(gesture.ingest(contact(0.40, 0.40, 1)).isEmpty)
    #expect(gesture.ingest(.lifted(1.06)).isEmpty)
    #expect(gesture.ingest(contact(0.40, 0.40, 1.12)).isEmpty)
    _ = gesture.ingest(contact(0.40, 0.55, 1.18))
    let locked = gesture.setSurfaceLocked(true, at: 1.20)
    #expect(scrolls(in: locked).map(\.phase) == [.ended])
    #expect(!gesture.hasMomentum)
    #expect(gesture.tick(at: 1.30).isEmpty)
    #expect(gesture.ingest(contact(0.70, 0.70, 1.32)).isEmpty)
}

private func contact(_ x: Double, _ y: Double, _ time: Double) -> TouchObservation {
    .contact(TouchContact(x: x, y: y, time: time))
}

private func pointerDelta(in effects: [SurfaceEffect]) -> PointerDelta? {
    for effect in effects {
        if case .pointer(let delta) = effect { return delta }
    }
    return nil
}

private func scrolls(in effects: [SurfaceEffect]) -> [ScrollStroke] {
    effects.compactMap { effect in
        if case .scroll(let stroke) = effect { stroke } else { nil }
    }
}

private func drags(in effects: [SurfaceEffect]) -> [DragStroke] {
    effects.compactMap { effect in
        if case .drag(let stroke) = effect { stroke } else { nil }
    }
}
