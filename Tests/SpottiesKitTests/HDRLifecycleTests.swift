import XCTest
@testable import SpottiesKit

/// Behaviour copied from BrightIntosh's GammaTechnique (see THIRD_PARTY_NOTICES.md).
final class HDRLifecycleTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)
    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    func testReadyAtCreationEngagesImmediately() {
        var l = HDRLifecycle()
        XCTAssertEqual(l.beginEngagement(edr: 1.2, now: t0), .ready(newlyEngaged: true))
        XCTAssertEqual(l.evaluate(edr: 1.5, asleep: false, triggerRendering: true, boostApplied: true, now: at(0.1)).availability,
                       .ready(newlyEngaged: false))
    }

    /// Not ready at creation: EDR must then read ready for 2 s before gamma is lifted, so the engagement ramp
    /// never gets a gamma write per frame.
    func testLateEngagementWaitsTwoSecondsOfStableHDR() {
        var l = HDRLifecycle()
        XCTAssertEqual(l.beginEngagement(edr: 1.0, now: t0), .unavailable(restore: false))
        XCTAssertEqual(l.evaluate(edr: 1.2, asleep: false, triggerRendering: true, boostApplied: false, now: at(0.3)).availability,
                       .unavailable(restore: false))
        XCTAssertEqual(l.evaluate(edr: 2.0, asleep: false, triggerRendering: true, boostApplied: false, now: at(1.0)).availability,
                       .unavailable(restore: false))
        XCTAssertEqual(l.evaluate(edr: 3.2, asleep: false, triggerRendering: true, boostApplied: false, now: at(2.4)).availability,
                       .ready(newlyEngaged: true))
        XCTAssertEqual(l.evaluate(edr: 3.2, asleep: false, triggerRendering: true, boostApplied: true, now: at(2.6)).availability,
                       .ready(newlyEngaged: false))
    }

    func testTransientLossRetainsGammaForFiveSeconds() {
        var l = HDRLifecycle()
        _ = l.beginEngagement(edr: 2, now: t0)
        XCTAssertEqual(l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: true, now: at(1)).availability,
                       .unavailable(restore: false))
        XCTAssertEqual(l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: true, now: at(4)).availability,
                       .unavailable(restore: false))
        XCTAssertEqual(l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: true, now: at(6.5)).availability,
                       .unavailable(restore: true))
    }

    func testLossWithoutBoostRestoresAtOnce() {
        var l = HDRLifecycle()
        _ = l.beginEngagement(edr: 2, now: t0)
        XCTAssertEqual(l.evaluate(edr: 1.0, asleep: false, triggerRendering: false, boostApplied: true, now: at(1)).availability,
                       .unavailable(restore: true))
    }

    func testRecoveryAfterLossNeedsTwoStableSeconds() {
        var l = HDRLifecycle()
        _ = l.beginEngagement(edr: 2, now: t0)
        _ = l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: true, now: at(1))
        XCTAssertEqual(l.evaluate(edr: 2.0, asleep: false, triggerRendering: true, boostApplied: true, now: at(2)).availability,
                       .unavailable(restore: false))
        XCTAssertEqual(l.evaluate(edr: 2.0, asleep: false, triggerRendering: true, boostApplied: true, now: at(4.1)).availability,
                       .ready(newlyEngaged: true))
    }

    func testEngagementTimeoutRetainsThenRecreatesTriggerOnce() {
        var l = HDRLifecycle()
        _ = l.beginEngagement(edr: 1.0, now: t0)
        var d = l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: false, now: at(10.1))
        XCTAssertFalse(d.recreateTrigger)
        d = l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: false, now: at(40.2))
        XCTAssertTrue(d.recreateTrigger)
        XCTAssertEqual(l.beginEngagement(edr: 1.0, now: at(40.2)), .unavailable(restore: false))
        _ = l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: false, now: at(50.3))
        XCTAssertEqual(l.state, .monitoringUnavailable)
        d = l.evaluate(edr: 1.0, asleep: false, triggerRendering: true, boostApplied: false, now: at(90))
        XCTAssertFalse(d.recreateTrigger)
    }

    func testSleepClosesTriggerAndWakeReengages() {
        var l = HDRLifecycle()
        _ = l.beginEngagement(edr: 2, now: t0)
        let asleep = l.evaluate(edr: 1.0, asleep: true, triggerRendering: false, boostApplied: true, now: at(1))
        XCTAssertEqual(asleep.availability, .unavailable(restore: true))
        XCTAssertTrue(asleep.closeTrigger)
        let awake = l.evaluate(edr: 1.0, asleep: false, triggerRendering: false, boostApplied: false, now: at(5))
        XCTAssertTrue(awake.openTrigger)
    }

    func testPollsFastWhileSettling() {
        var l = HDRLifecycle()
        _ = l.beginEngagement(edr: 1.0, now: t0)
        XCTAssertEqual(l.pollInterval, 0.25)
        _ = l.beginEngagement(edr: 2.0, now: at(1))
        XCTAssertEqual(l.pollInterval, 2)
    }
}

final class BoostGammaTests: XCTestCase {
    /// MacBook Pro XDR reference: EDR 3.2 at full SDR brightness, +0.59 gamma at full boost.
    func testFullBoostAtReferenceHeadroom() {
        XCTAssertEqual(BoostGamma.factor(fraction: 1, currentEdr: 3.2), 1.59, accuracy: 1e-6)
        XCTAssertEqual(BoostGamma.factor(fraction: 1, currentEdr: 2.0), 1.59, accuracy: 1e-6)
    }

    func testFactorShrinksAsHeadroomGrows() {
        XCTAssertEqual(BoostGamma.factor(fraction: 1, currentEdr: 9.6), 1.295, accuracy: 1e-6)
        XCTAssertEqual(BoostGamma.factor(fraction: 1, currentEdr: 16), 1, accuracy: 1e-6)
        XCTAssertEqual(BoostGamma.factor(fraction: 1, currentEdr: 30), 1, accuracy: 1e-6)
    }

    func testFractionScalesTheBonus() {
        XCTAssertEqual(BoostGamma.factor(fraction: 0.5, currentEdr: 3.2), 1.295, accuracy: 1e-6)
        XCTAssertEqual(BoostGamma.factor(fraction: 0, currentEdr: 3.2), 1, accuracy: 1e-6)
    }

    func testFractionFromBoostFactor() {
        XCTAssertEqual(BoostGamma.fraction(boost: 2, maxBoost: 2), 1)
        XCTAssertEqual(BoostGamma.fraction(boost: 1.5, maxBoost: 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(BoostGamma.fraction(boost: 0.9, maxBoost: 2), 0)
        XCTAssertEqual(BoostGamma.fraction(boost: 3, maxBoost: 2), 1)
    }

    /// BrightIntosh's fade: smoothstep over 0.2 s.
    func testSmoothstep() {
        XCTAssertEqual(Glide.eased(0), 0)
        XCTAssertEqual(Glide.eased(0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(Glide.eased(1), 1)
        XCTAssertEqual(Glide.eased(2), 1)
        XCTAssertEqual(Glide.duration, 0.2)
    }
}
