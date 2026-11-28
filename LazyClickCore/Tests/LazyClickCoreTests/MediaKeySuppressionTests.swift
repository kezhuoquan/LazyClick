import XCTest

@testable import LazyClickCore

final class MediaKeySuppressionTests: XCTestCase {
    private let mediaControls: [RemoteControl] = [.playPause, .mute, .volumeUp, .volumeDown]

    func testEveryMediaControlIsSuppressedAsChordWithNonMediaModifier() {
        for control in mediaControls {
            var suppression = MediaKeySuppression(modifier: .center)
            suppression.hidBegan(.center, at: 1)
            suppression.hidBegan(control, at: 1.01)

            XCTAssertEqual(suppression.consume(control, at: 1.02), .drop, "\(control)")

            suppression.hidEnded(control, at: 1.1)
            XCTAssertEqual(suppression.consume(control, at: 1.15), .drop, "late \(control)")
        }
    }

    func testEveryMediaModifierSuppressesOtherMediaChords() {
        for modifier in mediaControls {
            var suppression = MediaKeySuppression(modifier: modifier)
            suppression.hidBegan(modifier, at: 1)
            for control in mediaControls where control != modifier {
                suppression.hidBegan(control, at: 1.01)
                XCTAssertEqual(
                    suppression.consume(control, at: 1.02), .drop,
                    "\(modifier) + \(control)")
                suppression.hidEnded(control, at: 1.03)
            }
        }
    }

    func testSystemEventBeforeHIDClaimIsInvalidatedInsteadOfReplayed() throws {
        var suppression = MediaKeySuppression(modifier: .mute)
        suppression.hidBegan(.mute, at: 1)
        let token = try delayedToken(suppression.consume(.volumeUp, at: 1.01))

        suppression.hidBegan(.volumeUp, at: 1.02)

        XCTAssertFalse(suppression.shouldReplayPending(token, at: 1.1))
        XCTAssertEqual(suppression.consume(.volumeUp, at: 1.1), .drop)
    }

    func testChordStaysClaimedWhenModifierReleasesFirst() {
        var suppression = MediaKeySuppression(modifier: .mute)
        suppression.hidBegan(.mute, at: 1)
        suppression.hidBegan(.volumeDown, at: 1.01)
        suppression.hidEnded(.mute, at: 1.02)

        XCTAssertEqual(suppression.consume(.volumeDown, at: 1.03), .drop)

        suppression.hidEnded(.volumeDown, at: 1.04)
        XCTAssertEqual(suppression.consume(.volumeDown, at: 1.1), .drop)
        XCTAssertEqual(suppression.consume(.volumeDown, at: 1.17), .pass)
    }

    func testOrdinaryUnmodifiedMediaEventStillPasses() {
        var suppression = MediaKeySuppression(modifier: .mute)
        XCTAssertEqual(suppression.consume(.volumeUp, at: 1), .pass)
        XCTAssertEqual(suppression.consume(.playPause, at: 1), .pass)
    }

    func testUnclaimedKeyboardEventDuringModifierHoldReplays() throws {
        var suppression = MediaKeySuppression(modifier: .center)
        suppression.hidBegan(.center, at: 1)
        let token = try delayedToken(suppression.consume(.volumeUp, at: 1.01))

        XCTAssertTrue(suppression.shouldReplayPending(token, at: 1.09))
    }

    func testRemoteModifierClaimPreventsPendingReplay() throws {
        var suppression = MediaKeySuppression(modifier: .mute)
        let token = try delayedToken(suppression.consume(.mute, at: 1))

        suppression.hidBegan(.mute, at: 1.01)

        XCTAssertFalse(suppression.shouldReplayPending(token, at: 1.09))
        XCTAssertEqual(suppression.consume(.mute, at: 1.02), .drop)
    }

    func testCancelDrainsEveryActiveMediaControl() throws {
        var suppression = MediaKeySuppression(modifier: .center)
        suppression.hidBegan(.center, at: 1)
        let token = try delayedToken(suppression.consume(.volumeUp, at: 1.01))
        suppression.hidBegan(.volumeUp, at: 1.02)
        suppression.hidBegan(.playPause, at: 1.03)

        suppression.cancel(at: 1.04)

        XCTAssertFalse(suppression.shouldReplayPending(token, at: 1.1))
        XCTAssertEqual(suppression.consume(.volumeUp, at: 1.1), .drop)
        XCTAssertEqual(suppression.consume(.playPause, at: 1.1), .drop)
    }

    private func delayedToken(
        _ decision: MediaKeySuppression.Decision,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> MediaKeySuppression.Token {
        guard case .delay(let token) = decision else {
            XCTFail("Expected a delayed event, got \(decision)", file: file, line: line)
            throw TestError.expectedDelay
        }
        return token
    }

    private enum TestError: Error {
        case expectedDelay
    }
}
