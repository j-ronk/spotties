import XCTest
@testable import SpottiesKit

/// No trigger is ever shown on the dev machine: only nil-screen paths and pure helpers run here.
@MainActor
final class EDRBoosterTests: XCTestCase {
    /// BrightIntosh's position: the top-left point, under the MacBook's rounded corner.
    func testTriggerIsOnePointInTheTopLeftCorner() {
        let frame = NSRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertEqual(EDRBooster.triggerFrame(in: frame), NSRect(x: 0, y: 981, width: 1, height: 1))
        let offset = NSRect(x: -1512, y: 200, width: 1512, height: 982)
        XCTAssertEqual(EDRBooster.triggerFrame(in: offset), NSRect(x: -1512, y: 1181, width: 1, height: 1))
    }

    func testStopWithoutApplyIsSafe() {
        let booster = EDRBooster(screen: { nil }, gamma: nil)
        booster.stop()
        XCTAssertFalse(booster.hasWindow)
    }

    func testApplyWithoutScreenCreatesNoWindow() {
        let booster = EDRBooster(screen: { nil }, gamma: nil)
        booster.apply(factor: 1.5)
        XCTAssertFalse(booster.hasWindow)
    }

    func testEnvironmentWithoutScreenHasNoHeadroom() {
        XCTAssertEqual(SystemEnvironment(screen: { nil }).headroom, 1.0)
    }
}
