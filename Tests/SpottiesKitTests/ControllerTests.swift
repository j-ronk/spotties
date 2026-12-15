import XCTest
@testable import SpottiesKit

@MainActor
final class ControllerTests: XCTestCase {
    let config = CurveConfig()
    let mapping = PowerCurveMapping()
    var backlight: FakeBacklight!
    var dimmer: FakeDimmer!
    var booster: FakeBooster!
    var env: FakeEnvironment!

    override func setUp() {
        backlight = FakeBacklight(0.5)
        dimmer = FakeDimmer()
        booster = FakeBooster()
        env = FakeEnvironment()
    }

    private func make(_ settings: SpottiesSettings = SpottiesSettings()) -> BrightnessController {
        BrightnessController(config: config, mapping: mapping, backlight: backlight, dimmer: dimmer,
                             booster: booster, environment: env, settings: settings)
    }

    private func nits(_ step: Int) -> Double { Curve.nits(forLevel: Curve.level(forStep: step, config), config) }

    func testInitDerivesStepFromBacklight() {
        let c = make()
        let expected = Curve.nearestStep(forLevel: Curve.level(forNits: mapping.nits(forBacklight: 0.5), config), config)
        XCTAssertEqual(c.step, expected)
        XCTAssertTrue(backlight.writes.isEmpty)
    }

    func testStepUpDownClamped() {
        let c = make()
        c.setLevel(0)
        c.stepDown()
        XCTAssertEqual(c.step, 0)
        c.stepUp()
        XCTAssertEqual(c.step, 1)
        c.setLevel(1)
        c.stepUp()
        XCTAssertEqual(c.step, 28)
        c.stepDown()
        XCTAssertEqual(c.step, 27)
    }

    func testSetLevelSnaps() {
        let c = make()
        c.setLevel(0.52)  // 0.52 * 28 = 14.56
        XCTAssertEqual(c.step, 15)
    }

    func testDimAppliesDimmer() {
        let c = make()
        c.setLevel(0)
        XCTAssertEqual(c.output.zone, .dim)
        XCTAssertEqual(dimmer.factor!, 0.3 / mapping.minNits, accuracy: 1e-9)
        XCTAssertEqual(backlight.value, mapping.minBacklight, accuracy: 1e-9)
        XCTAssertNil(booster.factor)
    }

    func testLeavingDimResetsDimmer() {
        let c = make()
        c.setLevel(0)
        c.setLevel(0.6)
        XCTAssertNil(dimmer.factor)
        XCTAssertEqual(dimmer.resets, 1)
    }

    func testLeavingBoostStopsBooster() {
        let c = make()
        c.setLevel(1)
        XCTAssertEqual(c.output.zone, .boost)
        XCTAssertEqual(booster.factor!, 2.0, accuracy: 1e-9)
        XCTAssertEqual(backlight.value, 1)
        c.setLevel(0.6)
        XCTAssertNil(booster.factor)
        XCTAssertEqual(booster.stops, 1)
    }

    func testNativeNeverTouchesDimmerOrBooster() {
        let c = make()
        c.setLevel(0.6)
        c.reapply()
        XCTAssertEqual(dimmer.resets, 0)
        XCTAssertEqual(booster.stops, 0)
    }

    func testReapplyAfterWake() {
        let c = make()
        c.setLevel(0)
        let before = c.output
        dimmer.factor = nil
        c.reapply()
        XCTAssertEqual(c.output, before)
        XCTAssertEqual(dimmer.factor!, 0.3 / mapping.minNits, accuracy: 1e-9)

        c.setLevel(1)
        let boosted = c.output
        booster.factor = nil
        c.reapply()
        XCTAssertEqual(c.output, boosted)
        XCTAssertEqual(booster.factor!, 2.0, accuracy: 1e-9)
    }

    func testUnplugWithBoostOnBatteryOff() {
        var s = SpottiesSettings()
        s.boostOnBattery = false
        let c = make(s)
        c.setLevel(1)
        env.onBattery = true
        c.reapply()
        XCTAssertEqual(c.output.boostFactor, 1)
        XCTAssertEqual(c.output.backlight, 1, accuracy: 1e-9)
        XCTAssertNil(booster.factor)
        XCTAssertEqual(c.step, 28)
        env.onBattery = false
        c.reapply()
        XCTAssertEqual(c.output.boostFactor, 2.0, accuracy: 1e-9)
        XCTAssertEqual(c.step, 28)
    }

    func testBoostOffSettingClampsToSDR() {
        let c = make()
        c.setLevel(1)
        c.settings.boostAllowed = false
        XCTAssertEqual(c.ceilingNits, 500)
        XCTAssertNil(booster.factor)
        XCTAssertEqual(c.step, 28)
    }

    func testHeadroomDropClamps() {
        let c = make()
        c.setLevel(1)
        XCTAssertEqual(c.output.boostFactor, 2.0, accuracy: 1e-9)
        env.headroom = 1.4
        for _ in 0..<5 {
            c.reapply()
            XCTAssertEqual(c.output.boostFactor, 1.4, accuracy: 1e-9)
            XCTAssertEqual(booster.factor!, 1.4, accuracy: 1e-9)
            XCTAssertEqual(c.step, 28)
        }
        env.headroom = 2
        c.reapply()
        XCTAssertEqual(c.output.boostFactor, 2.0, accuracy: 1e-9)
    }

    /// Environment headroom is the panel's potential: without any, boost isn't offered and the booster stays off.
    func testNoPotentialHeadroomMeansNoBoost() {
        let c = make()
        c.setLevel(1)
        env.headroom = 1.0
        c.reapply()
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertEqual(c.output.backlight, 1, accuracy: 1e-9)
        XCTAssertNil(booster.factor)
        XCTAssertEqual(booster.stops, 1)
        env.headroom = 2
        c.reapply()
        XCTAssertEqual(booster.factor!, 2.0, accuracy: 1e-9)
    }

    func testReachableSteps() {
        let c = make()
        XCTAssertEqual(c.reachableSteps, 28)
        env.headroom = 1.4
        let expected = (0..<29).filter { nits($0) < 700 }.count
        XCTAssertEqual(c.reachableSteps, expected)
        XCTAssertLessThan(expected, 29)
    }

    func testStepUpStopsOneStepPastCeiling() {
        let c = make()
        env.headroom = 1.2  // 600 nits: between steps, so the press past the last reachable step lands on the ceiling
        let top = c.reachableSteps - 1
        c.setLevel(Curve.level(forStep: top, config))
        c.stepUp()
        XCTAssertEqual(c.step, top + 1)
        XCTAssertEqual(c.output.backlight, 1, accuracy: 1e-9)
        c.stepUp()
        XCTAssertEqual(c.step, top + 1)
    }

    func testStepDownFromClampedStepIsVisible() {
        let c = make()
        c.setLevel(1)
        env.headroom = 1.0
        c.reapply()
        let top = c.reachableSteps - 1
        c.stepDown()
        XCTAssertEqual(c.step, top)  // the step exactly on 500 is not reachable, so top is 22
        XCTAssertLessThan(mapping.nits(forBacklight: c.output.backlight), 500)
    }

    func testStepUpStopsAtStepOnExactCeiling() {
        let c = make()
        env.headroom = 1.0
        c.setLevel(Curve.level(forStep: c.reachableSteps - 1, config))
        c.stepUp()
        XCTAssertEqual(c.step, 23)  // exactly 500: the one-past press, no further dead presses
        c.stepUp()
        XCTAssertEqual(c.step, 23)
    }

    func testExternalChangeWins() {
        let c = make()
        c.setLevel(0)
        let writes = backlight.writes.count
        backlight.value = 0.4
        c.syncFromSystem()
        XCTAssertEqual(c.output.zone, .dim, "first changed read is held")
        c.syncFromSystem()
        XCTAssertNil(dimmer.factor)
        XCTAssertEqual(c.output.zone, .native)
        let expected = Curve.nearestStep(forLevel: Curve.level(forNits: mapping.nits(forBacklight: 0.4), config), config)
        XCTAssertEqual(c.step, expected)
        XCTAssertEqual(backlight.writes.count, writes)
    }

    /// macOS animates its own changes; reads mid-fade must not be followed until two reads agree.
    func testFollowWaitsForTheReadingToSettle() {
        let c = make()
        c.setLevel(0.6)
        let step = c.step
        for v in [0.553, 0.961, 0.689] {
            backlight.value = v
            c.syncFromSystem()
            XCTAssertEqual(c.step, step)
        }
        c.syncFromSystem()
        let expected = Curve.nearestStep(forLevel: Curve.level(forNits: mapping.nits(forBacklight: 0.689), config), config)
        XCTAssertEqual(c.step, expected)
    }

    /// Following macOS never writes the backlight, even when a later reapply (headroom, power, wake) comes in;
    /// writing the snapped step's value is what fought macOS's own fade. Our keys take over again.
    func testFollowingNeverWritesUntilOurKeysAreUsed() {
        let c = make()
        c.setLevel(0.6)
        let writes = backlight.writes.count
        backlight.value = 0.5625
        c.syncFromSystem()
        c.syncFromSystem()
        env.headroom = 3
        c.reapply()
        XCTAssertEqual(backlight.writes.count, writes)
        XCTAssertEqual(backlight.value, 0.5625)
        backlight.value = 0.8125
        c.syncFromSystem()
        c.syncFromSystem()
        c.reapply()
        XCTAssertEqual(backlight.writes.count, writes)
        XCTAssertEqual(c.output.zone, .native)
        c.stepUp()
        XCTAssertGreaterThan(backlight.writes.count, writes)
    }

    func testExternalChangeWhileBoostedStopsBoosterOnSecondRead() {
        let c = make()
        c.setLevel(1)
        backlight.value = 0.7
        c.syncFromSystem()
        XCTAssertEqual(c.output.zone, .boost)
        c.syncFromSystem()
        XCTAssertNil(booster.factor)
        XCTAssertEqual(booster.stops, 1)
        XCTAssertEqual(c.output.zone, .native)
    }

    /// A one-tick blip in the backlight reading while EDR is engaged must not drop the boost.
    func testBacklightJitterWhileBoostedKeepsBoost() {
        let c = make()
        c.setLevel(1)
        var changes = 0
        c.onChange = { _ in changes += 1 }
        for blip in [0.97, 0.9, 0.98] {
            backlight.value = blip
            c.syncFromSystem()
            backlight.value = 1
            c.syncFromSystem()
        }
        XCTAssertEqual(c.output.zone, .boost)
        XCTAssertEqual(booster.factor!, 2.0, accuracy: 1e-9)
        XCTAssertEqual(booster.stops, 0)
        XCTAssertEqual(changes, 0)
    }

    /// Two different readings in a row are still moving; wait for the value to hold.
    func testMovingReadingWhileBoostedWaitsForItToSettle() {
        let c = make()
        c.setLevel(1)
        backlight.value = 0.8
        c.syncFromSystem()
        backlight.value = 0.6
        c.syncFromSystem()
        XCTAssertEqual(c.output.zone, .boost)
        c.syncFromSystem()
        XCTAssertEqual(c.output.zone, .native)
    }

    /// Lowering the backlight raises headroom, so an environment reapply lands right after a slider move;
    /// it must not write 1.0 back over the user's value before the next tick confirms it.
    func testEnvironmentReapplyDoesNotOverrideAPendingSliderMove() {
        let c = make()
        c.setLevel(1)
        let writes = backlight.writes.count
        backlight.value = 0.7
        c.syncFromSystem()
        env.headroom = 2.5
        c.reapply()
        XCTAssertEqual(backlight.value, 0.7)
        XCTAssertEqual(backlight.writes.count, writes)
        c.syncFromSystem()
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertNil(booster.factor)
    }

    func testKeyPressOverridesAPendingReading() {
        let c = make()
        c.setLevel(1)
        backlight.value = 0.7
        c.syncFromSystem()
        c.stepDown()
        XCTAssertNotEqual(backlight.value, 0.7)
        c.syncFromSystem()
        XCTAssertEqual(c.step, 27)
    }

    func testSyncIgnoresOwnWrites() {
        let c = make()
        c.setLevel(0)
        var changes = 0
        c.onChange = { _ in changes += 1 }
        c.syncFromSystem()
        XCTAssertEqual(changes, 0)
        XCTAssertNotNil(dimmer.factor)
    }

    func testNoRedundantWrites() {
        let c = make()
        c.reapply()
        c.reapply()
        XCTAssertEqual(backlight.writes.count, 1)
    }

    func testRestoreStock() {
        let c = make()
        c.setLevel(0)
        c.restoreStock()
        XCTAssertNil(dimmer.factor)
        c.setLevel(1)
        c.restoreStock()
        XCTAssertNil(booster.factor)
        XCTAssertEqual(backlight.value, 1)
    }

    func testOnChangeFires() {
        let c = make()
        var changes = 0
        c.onChange = { _ in changes += 1 }
        c.stepUp()
        XCTAssertEqual(changes, 1)
    }

    // MARK: Extra dark off: the bottom stops at stock's lowest step, as boost off stops the top at the ceiling.

    private func noExtraDark() -> SpottiesSettings {
        var s = SpottiesSettings()
        s.extraDarkAllowed = false
        return s
    }

    func testLowestStepFollowsTheSetting() {
        let c = make()
        XCTAssertEqual(c.lowestStep, 0)
        c.settings.extraDarkAllowed = false
        XCTAssertEqual(c.lowestStep, config.stockMinStep)
        XCTAssertEqual(nits(c.lowestStep), mapping.minNits, accuracy: 1e-9)
    }

    func testStepDownStopsAtStockMinWithoutExtraDark() {
        let c = make(noExtraDark())
        c.setLevel(Curve.level(forStep: 7, config))
        c.stepDown()
        c.stepDown()
        XCTAssertEqual(c.step, 5)
        var changes = 0
        c.onChange = { _ in changes += 1 }
        c.stepDown()
        XCTAssertEqual(c.step, 5)
        XCTAssertEqual(changes, 0, "a press at the floor changes nothing")
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertNil(dimmer.factor)
        XCTAssertEqual(dimmer.resets, 0)
    }

    func testSliderSnapsToStockMinWithoutExtraDark() {
        let c = make(noExtraDark())
        for level in [0, 0.05, Curve.level(forStep: 4, config)] {
            c.setLevel(level)
            XCTAssertEqual(c.step, 5)
            XCTAssertEqual(c.output.zone, .native)
            XCTAssertEqual(c.output.backlight, mapping.minBacklight, accuracy: 1e-9)
        }
        XCTAssertNil(dimmer.factor)
        c.setLevel(Curve.level(forStep: 6, config))
        XCTAssertEqual(c.step, 6)
    }

    func testTurningExtraDarkOffWhileDimmedGlidesUpAndDropsDimming() {
        let driver = ManualFrameDriver()
        let c = BrightnessController(config: config, mapping: mapping, backlight: backlight, dimmer: dimmer,
                                     booster: booster, environment: env, settings: SpottiesSettings(),
                                     frameDriver: driver)
        c.setLevel(0)
        driver.advance(to: Glide.duration)
        XCTAssertNotNil(dimmer.factor)
        c.settings.extraDarkAllowed = false
        XCTAssertEqual(c.step, 5)
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertTrue(driver.running, "the change glides")
        driver.advance(to: Glide.duration)
        XCTAssertNil(dimmer.factor)
        XCTAssertEqual(backlight.value, mapping.minBacklight, accuracy: 1e-9)
    }

    func testTurningExtraDarkOffAboveTheFloorDoesNotMove() {
        let c = make()
        c.setLevel(Curve.level(forStep: 12, config))
        c.settings.extraDarkAllowed = false
        XCTAssertEqual(c.step, 12)
    }

    func testTurningExtraDarkBackOnDoesNotMove() {
        let c = make()
        c.setLevel(0)
        c.settings.extraDarkAllowed = false
        c.settings.extraDarkAllowed = true
        XCTAssertEqual(c.step, 5)
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertNil(dimmer.factor)
        c.stepDown()
        XCTAssertEqual(c.step, 4)
        XCTAssertEqual(c.output.zone, .dim)
    }

    func testBothOffIsTheStockRange() {
        var s = noExtraDark()
        s.boostAllowed = false
        let c = make(s)
        c.setLevel(0)
        XCTAssertEqual(c.step, 5)
        XCTAssertEqual(c.output.zone, .native)
        c.setLevel(1)
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertEqual(c.output.backlight, 1, accuracy: 1e-9)
        XCTAssertNil(booster.factor)
        XCTAssertNil(dimmer.factor)
        // Every step between the two ends is a visible change.
        c.setLevel(Curve.level(forStep: c.lowestStep, config))
        var seen = [c.output.backlight]
        while true {
            let before = c.step
            c.stepUp()
            if c.step == before { break }
            seen.append(c.output.backlight)
        }
        XCTAssertEqual(c.step, 23)
        XCTAssertEqual(seen.count, 23 - 5 + 1)
        XCTAssertEqual(Set(seen).count, seen.count)
        for _ in 0..<30 { c.stepDown() }
        XCTAssertEqual(c.step, 5)
    }

    func testInitHonoursTheFloor() {
        backlight = FakeBacklight(mapping.minBacklight)
        let c = make(noExtraDark())
        XCTAssertGreaterThanOrEqual(c.step, 5)
    }
}
