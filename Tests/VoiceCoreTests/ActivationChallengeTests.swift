import XCTest
@testable import VoiceCore

final class ActivationChallengeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testMakeProducesBase64URLOf32Bytes() {
        let a = ActivationChallenge.make(now: t0)
        let b = ActivationChallenge.make(now: t0)
        XCTAssertEqual(a.state.count, 43) // 32バイト → パディングなし base64url
        XCTAssertNil(a.state.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")))
        XCTAssertNotEqual(a.state, b.state)
    }

    func testMatchingStateIsAccepted() {
        let c = ActivationChallenge.make(now: t0)
        var pending: ActivationChallenge? = c
        XCTAssertTrue(ActivationChallenge.consume(c.state, pending: &pending, now: t0.addingTimeInterval(3600)))
        XCTAssertNil(pending)
    }

    func testMismatchOrMissingIsRejectedAndKeepsPending() {
        let c = ActivationChallenge.make(now: t0)
        var pending: ActivationChallenge? = c
        XCTAssertFalse(ActivationChallenge.consume("wrong", pending: &pending, now: t0))
        XCTAssertFalse(ActivationChallenge.consume(nil, pending: &pending, now: t0))
        XCTAssertEqual(pending, c)
        var none: ActivationChallenge? = nil
        XCTAssertFalse(ActivationChallenge.consume(c.state, pending: &none, now: t0))
    }

    func testExpiredIsRejected() {
        let c = ActivationChallenge.make(now: t0)
        var pending: ActivationChallenge? = c
        XCTAssertFalse(ActivationChallenge.consume(c.state, pending: &pending, now: t0.addingTimeInterval(24 * 3600 + 1)))
        XCTAssertNil(pending)
        // ちょうど24時間以内なら有効
        pending = c
        XCTAssertTrue(ActivationChallenge.consume(c.state, pending: &pending, now: t0.addingTimeInterval(24 * 3600)))
    }

    func testSecondUseIsRejected() {
        let c = ActivationChallenge.make(now: t0)
        var pending: ActivationChallenge? = c
        XCTAssertTrue(ActivationChallenge.consume(c.state, pending: &pending, now: t0))
        XCTAssertFalse(ActivationChallenge.consume(c.state, pending: &pending, now: t0))
    }
}
