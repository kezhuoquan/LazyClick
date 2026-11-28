import XCTest

@testable import LazyClickCore

final class ControlMappingTests: XCTestCase {
    func testRecommendedMappingUsesMuteAndIncludesNewDefaults() {
        let mapping = ControlMapping.recommended
        XCTAssertEqual(mapping.modifier, .mute)
        XCTAssertEqual(mapping.global.action(for: .button(.mute)), .media(.mute))
        XCTAssertEqual(mapping.global.action(for: .button(.center, modifier: .mute)), .mouse(.rightClick))
        XCTAssertEqual(
            mapping.global.action(for: .button(.tv, modifier: .mute)),
            .shortcut(KeyboardShortcut(keyCode: 48, modifiers: [.command])))
        XCTAssertNil(mapping.global.action(for: .button(.power)))
    }

    func testMappingRoundTripsStableTriggerAndShortcutValues() throws {
        var mapping = ControlMapping.recommended
        mapping.applications["com.apple.Safari"] = ApplicationMapping(
            displayName: "Safari",
            overrides: [
                .button(.tv): .action(.shortcut(KeyboardShortcut(keyCode: 17, modifiers: [.command]))),
                .button(.back): .disabled,
                .touch(.doubleTap, modifier: .mute): .action(.mouse(.doubleClick)),
            ]
        )
        let data = try JSONEncoder().encode(mapping)
        XCTAssertEqual(try JSONDecoder().decode(ControlMapping.self, from: data), mapping)
    }

    func testApplicationCanInheritOverrideOrDisable() {
        var mapping = ControlMapping.recommended
        let trigger = InputTrigger.button(.tv)
        let custom = MappingAction.mouse(.doubleClick)
        let safari = InputContext(applicationBundleID: "com.apple.Safari")
        let resolverWithoutOverride = MappingResolver(mapping: mapping)
        XCTAssertEqual(
            resolverWithoutOverride.resolve(trigger, context: safari),
            .action(mapping.global.action(for: trigger)!))

        mapping.applications["com.apple.Safari"] = ApplicationMapping(
            displayName: "Safari", overrides: [trigger: .action(custom)])
        XCTAssertEqual(MappingResolver(mapping: mapping).resolve(trigger, context: safari), .action(custom))

        mapping.applications["com.apple.Safari"]?.setEntry(.disabled, for: trigger)
        XCTAssertEqual(MappingResolver(mapping: mapping).resolve(trigger, context: safari), .disabled)
    }

    func testTextInputFixesOnlyUnmodifiedButtons() {
        var mapping = ControlMapping.recommended
        let center = InputTrigger.button(.center)
        mapping.global.bind(center, to: .mouse(.rightClick))
        mapping.applications["com.example.Editor"] = ApplicationMapping(
            displayName: "Editor", overrides: [center: .action(.media(.playPause))])
        let context = InputContext(applicationBundleID: "com.example.Editor", textInputActive: true)
        let resolver = MappingResolver(mapping: mapping)
        XCTAssertEqual(
            resolver.resolve(center, context: context),
            .action(.repeatingShortcut(.returnKey)))

        let chord = InputTrigger.button(.center, modifier: .mute)
        mapping.applications["com.example.Editor"]?.setEntry(.action(.media(.nextTrack)), for: chord)
        XCTAssertEqual(
            MappingResolver(mapping: mapping).resolve(chord, context: context),
            .action(.media(.nextTrack)))
    }

    func testFixedTouchMappingsIncludeDoubleClickAndModifierDrag() {
        let resolver = MappingResolver(mapping: .recommended)
        XCTAssertEqual(resolver.resolve(.touch(.singleTap)), .action(.mouse(.leftClick)))
        XCTAssertEqual(resolver.resolve(.touch(.doubleTap)), .action(.mouse(.doubleClick)))
        XCTAssertEqual(resolver.resolve(.touch(.doubleTapHoldMove)), .action(.surface(.scroll)))
        XCTAssertEqual(resolver.resolve(.touch(.move, modifier: .mute)), .action(.surface(.drag)))
        XCTAssertEqual(resolver.resolve(.touch(.move, modifier: .center)), .unhandled)
    }

    func testUnassignedChordDoesNotFallBackToSingleButton() {
        var mapping = ControlMapping.recommended
        mapping.global.unbind(.button(.back, modifier: .mute))
        let resolver = MappingResolver(mapping: mapping)
        XCTAssertEqual(resolver.resolve(.button(.back, modifier: .mute)), .unhandled)
        XCTAssertNotEqual(
            resolver.resolve(.button(.back, modifier: .mute)),
            resolver.resolve(.button(.back)))
    }
}

final class ButtonChordTrackerTests: XCTestCase {
    func testShortModifierTapFiresOnlyOnRelease() {
        var tracker = ButtonChordTracker(modifier: .mute)
        XCTAssertTrue(tracker.ingest(RemoteEvent(control: .mute, phase: .began), at: 1).isEmpty)
        let events = tracker.ingest(RemoteEvent(control: .mute, phase: .ended), at: 1.2)
        XCTAssertEqual(events.map(\.phase), [.began, .ended])
        XCTAssertEqual(events.map(\.trigger), [.button(.mute), .button(.mute)])
    }

    func testLongPressAndDragSuppressModifierTap() {
        var tracker = ButtonChordTracker(modifier: .mute)
        _ = tracker.ingest(RemoteEvent(control: .mute, phase: .began), at: 1)
        XCTAssertTrue(tracker.ingest(RemoteEvent(control: .mute, phase: .ended), at: 1.5).isEmpty)

        _ = tracker.ingest(RemoteEvent(control: .mute, phase: .began), at: 2)
        XCTAssertTrue(
            tracker.ingest(
                RemoteEvent(control: .mute, phase: .ended), at: 2.1, modifierDragEngaged: true
            ).isEmpty)
    }

    func testChordClaimsHoldAndReleasesOriginalTriggerAfterModifierLifts() {
        var tracker = ButtonChordTracker(modifier: .mute)
        _ = tracker.ingest(RemoteEvent(control: .mute, phase: .began), at: 1)
        let began = tracker.ingest(RemoteEvent(control: .tv, phase: .began), at: 1.1)
        XCTAssertEqual(began, [RecognizedInput(trigger: .button(.tv, modifier: .mute), phase: .began)])
        XCTAssertTrue(tracker.ingest(RemoteEvent(control: .mute, phase: .ended), at: 1.2).isEmpty)
        let ended = tracker.ingest(RemoteEvent(control: .tv, phase: .ended), at: 1.3)
        XCTAssertEqual(ended, [RecognizedInput(trigger: .button(.tv, modifier: .mute), phase: .ended)])
    }

    func testOrdinaryButtonKeepsBeganAndEndedPhases() {
        var tracker = ButtonChordTracker(modifier: .mute)
        XCTAssertEqual(
            tracker.ingest(RemoteEvent(control: .siri, phase: .began), at: 1),
            [RecognizedInput(trigger: .button(.siri), phase: .began)])
        XCTAssertEqual(
            tracker.ingest(RemoteEvent(control: .siri, phase: .ended), at: 1.4),
            [RecognizedInput(trigger: .button(.siri), phase: .ended)])
    }
}
