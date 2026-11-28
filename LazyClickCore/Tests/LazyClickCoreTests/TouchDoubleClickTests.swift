import Foundation
import Testing

@testable import LazyClickCore

@Suite struct TouchDoubleClickTests {
    @Test func twoQualifyingTapsEmitOneDoubleClickOnSecondLift() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.41, 0.40, 1.16)).isEmpty)
        #expect(gesture.ingest(.lifted(1.24)) == [.doubleClick])
        #expect(!gesture.hasDeferredClick)
        #expect(!gesture.needsTick)
        #expect(gesture.tick(at: 1.24 + GestureTuning.standard.doubleTapGap + 0.01).isEmpty)
        #expect(gesture.ingest(.lifted(1.25)).isEmpty)
    }

    @Test func aLoneTapStillEmitsADelayedSingleClick() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.hasDeferredClick)
        #expect(gesture.tick(at: 1.08 + GestureTuning.standard.doubleTapGap).isEmpty)
        #expect(gesture.tick(at: 1.08 + GestureTuning.standard.doubleTapGap + 0.01) == [.click])
    }

    @Test func aSecondTapHeldTooLongDoesNotDoubleClick() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1.16)).isEmpty)
        #expect(gesture.ingest(.lifted(1.16 + GestureTuning.standard.tapDuration + 0.01)).isEmpty)
        #expect(gesture.tick(at: 2).isEmpty)
    }

    @Test func aSecondTapBeyondTapTravelDoesNotDoubleClick() {
        var tuning = GestureTuning.standard
        tuning.scrollCommit = 0.20
        var gesture = TouchGesture(tuning: tuning)

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1.16)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40 + tuning.tapTravel + 0.01, 0.40, 1.20)).isEmpty)
        #expect(gesture.ingest(.lifted(1.24)).isEmpty)
        #expect(gesture.tick(at: 2).isEmpty)
    }

    @Test func aSecondTouchAfterTheGapProducesSingleClicks() {
        var gesture = TouchGesture()
        let secondDown = 1.08 + GestureTuning.standard.doubleTapGap + 0.01

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, secondDown)) == [.click])
        #expect(gesture.ingest(.lifted(secondDown + 0.08)).isEmpty)
        #expect(gesture.tick(at: secondDown + 0.08 + GestureTuning.standard.doubleTapGap + 0.01) == [.click])
    }

    @Test func aSecondTouchTooFarAwayProducesSingleClicks() {
        var gesture = TouchGesture()
        let secondDown = 1.16

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.70, 0.40, secondDown)) == [.click])
        #expect(gesture.ingest(.lifted(secondDown + 0.08)).isEmpty)
        #expect(gesture.tick(at: secondDown + 0.08 + GestureTuning.standard.doubleTapGap + 0.01) == [.click])
    }

    @Test func aSecondContactThatScrollsNeverDoubleClicks() {
        var tuning = GestureTuning.standard
        tuning.inertiaStart = .infinity
        var gesture = TouchGesture(tuning: tuning)

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.41, 0.40, 1.16)).isEmpty)
        let scrolled = gesture.ingest(doubleClickContact(0.51, 0.40, 1.60))
        #expect(
            scrolled.contains { effect in
                if case .scroll(let stroke) = effect { return stroke.phase == .began }
                return false
            })
        #expect(!scrolled.contains(.doubleClick))

        let lifted = gesture.ingest(.lifted(1.68))
        #expect(!lifted.contains(.click))
        #expect(!lifted.contains(.doubleClick))
        #expect(gesture.tick(at: 2.20).isEmpty)
    }

    @Test func resetCancelsThePendingTap() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.reset().isEmpty)
        #expect(gesture.tick(at: 1.60).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1.70)).isEmpty)
        #expect(gesture.ingest(.lifted(1.78)).isEmpty)
        #expect(gesture.tick(at: 2.24) == [.click])
    }

    @Test func interruptionCancelsThePendingTap() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.ingest(.interrupted(1.10)).isEmpty)
        #expect(gesture.ingest(.lifted(1.12)).isEmpty)
        #expect(gesture.tick(at: 1.60).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1.70)).isEmpty)
        #expect(gesture.ingest(.lifted(1.78)).isEmpty)
        #expect(gesture.tick(at: 2.24) == [.click])
    }

    @Test func surfaceLockCancelsThePendingTap() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.setSurfaceLocked(true, at: 1.10).isEmpty)
        #expect(gesture.setSurfaceLocked(false, at: 1.12).isEmpty)
        #expect(gesture.tick(at: 1.60).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1.70)).isEmpty)
        #expect(gesture.ingest(.lifted(1.78)).isEmpty)
        #expect(gesture.tick(at: 2.24) == [.click])
    }

    @Test func modifierDownCancelsThePendingTap() {
        var gesture = TouchGesture()

        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1)).isEmpty)
        #expect(gesture.ingest(.lifted(1.08)).isEmpty)
        #expect(gesture.setModifierDown(true, at: 1.10).isEmpty)
        #expect(gesture.setModifierDown(false, at: 1.12).isEmpty)
        #expect(gesture.tick(at: 1.60).isEmpty)
        #expect(gesture.ingest(doubleClickContact(0.40, 0.40, 1.70)).isEmpty)
        #expect(gesture.ingest(.lifted(1.78)).isEmpty)
        #expect(gesture.tick(at: 2.24) == [.click])
    }
}

private func doubleClickContact(_ x: Double, _ y: Double, _ time: Double) -> TouchObservation {
    .contact(TouchContact(x: x, y: y, time: time))
}
