import XCTest
@testable import SpottiesKit

@MainActor
final class GlideTests: XCTestCase {
    let config = CurveConfig()
    let mapping = PowerCurveMapping()
    var backlight: FakeBacklight!
    var dimmer: FakeDimmer!
    var booster: FakeBooster!
    var env: FakeEnvironment!
    var driver: ManualFrameDriver!

    override func setUp() {
        backlight = FakeBacklight(0.5)
        dimmer = FakeDimmer()
        booster = FakeBooster()
        env = FakeEnvironment()
        driver = ManualFrameDriver()
    }

    private func make() -> BrightnessController {
        BrightnessController(config: config, mapping: mapping, backlight: backlight, dimmer: dimmer,
                             booster: booster, environment: env, settings: SpottiesSettings(), frameDriver: driver)
    }

    private func nits(_ step: Int) -> Double { Curve.nits(forLevel: Curve.level(forStep: step, config), config) }

    func testStepGlidesInsteadOfJumping() {
        let c = make()
        let start = backlight.value
        c.stepUp()
        XCTAssertEqual(c.output.zone, .native, "zone reflects the target at once")
        XCTAssertEqual(backlight.value, start, "nothing moves before the first frame")
        driver.advance(to: Glide.duration / 2)
        XCTAssertGreaterThan(backlight.value, start)
        let target = mapping.backlight(forNits: nits(c.step))
        XCTAssertLessThan(backlight.value, target)
        driver.advance(to: Glide.duration)
        XCTAssertEqual(backlight.value, target, accuracy: 1e-9)
        XCTAssertFalse(driver.running)
    }

    /// Crossing into dim mid-glide must be continuous: the first dim frame starts near factor 1.
    func testGlideIntoDimIsContinuous() {
        backlight.value = mapping.backlight(forNits: 6)
        let c = make()
        c.setLevel(0)
        var factors: [Double] = []
        for i in 1...20 {
            driver.advance(to: Glide.duration * Double(i) / 20)
            if let f = dimmer.factor { factors.append(f) }
        }
        XCTAssertFalse(factors.isEmpty)
        XCTAssertGreaterThan(factors.first!, 0.5)
        XCTAssertEqual(factors.last!, 0.3 / mapping.minNits, accuracy: 1e-9)
        for (a, b) in zip(factors, factors.dropFirst()) { XCTAssertLessThanOrEqual(b, a + 1e-12) }
        XCTAssertEqual(backlight.value, mapping.minBacklight, accuracy: 1e-9)
    }

    func testGlideIntoBoostRaisesBoostSmoothly() {
        backlight.value = 1
        let c = make()
        c.setLevel(1)
        var boosts: [Double] = []
        for i in 1...20 {
            driver.advance(to: Glide.duration * Double(i) / 20)
            if let f = booster.factor { boosts.append(f) }
        }
        XCTAssertEqual(boosts.last!, 2, accuracy: 1e-9)
        for (a, b) in zip(boosts, boosts.dropFirst()) { XCTAssertGreaterThanOrEqual(b, a - 1e-12) }
    }

    func testKeyMidGlideRetargetsFromWhereItIs() {
        let c = make()
        c.stepUp()
        driver.advance(to: Glide.duration / 2)
        let mid = backlight.value
        c.stepUp()
        XCTAssertEqual(driver.starts, 2)
        driver.advance(to: 0.001)
        XCTAssertEqual(backlight.value, mid, accuracy: 0.002, "a retarget starts from the shown value, not the old target")
        driver.advance(to: Glide.duration)
        XCTAssertEqual(backlight.value, mapping.backlight(forNits: nits(c.step)), accuracy: 1e-9)
    }

    func testOwnGlideWritesAreNotExternalChanges() {
        let c = make()
        c.setLevel(0.9)
        driver.advance(to: Glide.duration / 3)
        var changes = 0
        c.onChange = { _ in changes += 1 }
        c.syncFromSystem()
        XCTAssertEqual(changes, 0)
        XCTAssertTrue(driver.running)
    }

    func testExternalChangeStopsGlide() {
        let c = make()
        c.setLevel(0.9)
        driver.advance(to: Glide.duration / 3)
        backlight.value = 0.2
        c.syncFromSystem()
        c.syncFromSystem()
        XCTAssertFalse(driver.running)
        XCTAssertEqual(c.output.zone, .native)
    }

    func testEnvironmentReapplyWithSameTargetDoesNotRestartGlide() {
        let c = make()
        c.stepUp()
        driver.advance(to: 0.05)
        c.reapply()
        XCTAssertEqual(driver.starts, 1)
    }

    func testRestoreStockStopsGlide() {
        let c = make()
        c.setLevel(1)
        driver.advance(to: 0.1)
        c.restoreStock()
        XCTAssertFalse(driver.running)
    }

    /// With boost off the target is exactly 500 nits; the last frame must land on it, not an ulp into boost.
    func testGlideEndingOnTheSDRCeilingNeverTouchesBoost() {
        var s = SpottiesSettings()
        s.boostAllowed = false
        backlight.value = 0.5
        let c = BrightnessController(config: config, mapping: mapping, backlight: backlight, dimmer: dimmer,
                                     booster: booster, environment: env, settings: s, frameDriver: driver)
        c.setLevel(1)
        for i in 1...10 { driver.advance(to: Glide.duration * Double(i) / 10) }
        XCTAssertFalse(driver.running)
        XCTAssertEqual(booster.stops, 0)
        XCTAssertNil(booster.factor)
        XCTAssertEqual(backlight.value, 1, accuracy: 1e-12)
    }

    /// A reading on hold freezes the glide; if it was a blip the glide's target is applied once it clears.
    func testGlideFreezesWhileAReadingIsOnHold() {
        var settings = SpottiesSettings()
        settings.boostOnBattery = false
        backlight.value = 1
        let c = BrightnessController(config: config, mapping: mapping, backlight: backlight, dimmer: dimmer,
                                     booster: booster, environment: env, settings: settings, frameDriver: driver)
        c.setLevel(1)
        driver.advance(to: Glide.duration)
        XCTAssertEqual(booster.factor!, 2, accuracy: 1e-9)
        backlight.value = 0.97
        c.syncFromSystem()
        env.onBattery = true
        c.reapply()
        XCTAssertTrue(driver.running)
        driver.advance(to: Glide.duration / 2)
        driver.advance(to: Glide.duration)
        XCTAssertEqual(booster.factor!, 2, accuracy: 1e-9, "frozen while the reading is on hold")
        XCTAssertEqual(backlight.value, 0.97)
        backlight.value = 1
        c.syncFromSystem()
        XCTAssertNil(booster.factor)
        XCTAssertEqual(c.output.zone, .native)
        XCTAssertEqual(backlight.value, 1, accuracy: 1e-12)
    }
}
