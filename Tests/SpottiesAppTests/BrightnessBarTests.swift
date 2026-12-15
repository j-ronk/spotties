import CoreGraphics
import SpottiesKit
import XCTest

final class BrightnessBarTests: XCTestCase {
    private let zones: [Zone] = Array(repeating: .dim, count: 3) + Array(repeating: .native, count: 4)
        + Array(repeating: .boost, count: 3)

    func testSeamsSitBetweenZones() {
        // 10 steps: zones change after step 2 and after step 6.
        XCTAssertEqual(BrightnessBar.seams(zones), [2.5 / 9, 6.5 / 9])
        XCTAssertEqual(BrightnessBar.seams([.native, .native, .boost]), [0.75])
        XCTAssertEqual(BrightnessBar.seams([.native, .native]), [])
        XCTAssertEqual(BrightnessBar.seams([]), [])
    }

    func testKnobStaysOnTrack() {
        XCTAssertEqual(BrightnessBar.knobCenter(fraction: 0, length: 200, knob: 18), 9)
        XCTAssertEqual(BrightnessBar.knobCenter(fraction: 1, length: 200, knob: 18), 191)
        XCTAssertEqual(BrightnessBar.knobCenter(fraction: 0.5, length: 200, knob: 18), 100)
        XCTAssertEqual(BrightnessBar.knobCenter(fraction: 7, length: 200, knob: 18), 191)
        XCTAssertEqual(BrightnessBar.knobCenter(fraction: 0.5, length: 10, knob: 18), 9)
    }

    func testTopStepClampsToLastStep() {
        XCTAssertEqual(BrightnessBar.topStep(reachable: 32, steps: 32), 31)
        XCTAssertEqual(BrightnessBar.topStep(reachable: 29, steps: 32), 29)
        XCTAssertEqual(BrightnessBar.topStep(reachable: 0, steps: 32), 0)
    }

    func testZonesClampOnlyTheTopUsableStep() {
        let mapping = PowerCurveMapping(minNits: 4, maxNits: 500)
        let nits: [Double] = [1, 3, 10, 200, 480, 600, 900]
        // Ceiling 500: step 5 (600) is the top usable step and lands on 500, so it shows as native.
        let z = BrightnessBar.zones(nits: nits, reachable: 5, ceilingNits: 500, mapping: mapping)
        XCTAssertEqual(z, [.dim, .dim, .native, .native, .native, .native, .boost])
        let full = BrightnessBar.zones(nits: nits, reachable: 7, ceilingNits: 1000, mapping: mapping)
        XCTAssertEqual(full, [.dim, .dim, .native, .native, .native, .boost, .boost])
    }

    func testSymbolFollowsZone() {
        XCTAssertEqual(BrightnessBar.symbol(for: .dim), "sun.min")
        XCTAssertEqual(BrightnessBar.symbol(for: .native), "sun.max")
        XCTAssertEqual(BrightnessBar.symbol(for: .boost), "sun.max.fill")
    }

    func testSliderStepFromFraction() {
        XCTAssertEqual(BrightnessBar.step(atFraction: 0, steps: 32, reachable: 32), 0)
        XCTAssertEqual(BrightnessBar.step(atFraction: 1, steps: 32, reachable: 32), 31)
        XCTAssertEqual(BrightnessBar.step(atFraction: 0.5, steps: 32, reachable: 32), 16)
        XCTAssertEqual(BrightnessBar.step(atFraction: -3, steps: 32, reachable: 32), 0)
        XCTAssertEqual(BrightnessBar.step(atFraction: 1, steps: 32, reachable: 29), 29)
    }

    func testSliderStepStopsAtTheFloor() {
        XCTAssertEqual(BrightnessBar.step(atFraction: 0, steps: 29, reachable: 29, lowest: 5), 5)
        XCTAssertEqual(BrightnessBar.step(atFraction: 4 / 28, steps: 29, reachable: 29, lowest: 5), 5)
        XCTAssertEqual(BrightnessBar.step(atFraction: 6 / 28, steps: 29, reachable: 29, lowest: 5), 6)
        // Both ends limited: the stock range only.
        XCTAssertEqual(BrightnessBar.step(atFraction: 1, steps: 29, reachable: 23, lowest: 5), 23)
        XCTAssertEqual(BrightnessBar.step(atFraction: -1, steps: 29, reachable: 23, lowest: 5), 5)
    }

    func testFractionRoundTrips() {
        for s in 0..<32 {
            XCTAssertEqual(BrightnessBar.step(atFraction: BrightnessBar.fraction(forStep: s, steps: 32),
                                              steps: 32, reachable: 32), s)
        }
        XCTAssertEqual(BrightnessBar.fraction(forStep: 40, steps: 32), 1)
    }

    func testDegenerateStepCounts() {
        XCTAssertEqual(BrightnessBar.topStep(reachable: 5, steps: 0), 0)
        XCTAssertEqual(BrightnessBar.step(atFraction: 0.7, steps: 1, reachable: 1), 0)
        XCTAssertEqual(BrightnessBar.fraction(forStep: 3, steps: 1), 0)
        XCTAssertEqual(BrightnessBar.fraction(forStep: 0, steps: 0), 0)
        XCTAssertEqual(BrightnessBar.zones(nits: [], reachable: 0, ceilingNits: 500, mapping: PowerCurveMapping()), [])
    }

    func testStockSeamsIgnoreTheCeiling() {
        // Ticks come from unclamped zones, so turning boost off doesn't move the stock-max tick.
        let nits: [Double] = [1, 100, 450, 600, 900]
        let mapping = PowerCurveMapping()
        let clamped = BrightnessBar.zones(nits: nits, reachable: 3, ceilingNits: 500, mapping: mapping)
        let stock = BrightnessBar.zones(nits: nits, reachable: nits.count, ceilingNits: .infinity, mapping: mapping)
        XCTAssertEqual(BrightnessBar.seams(stock), [0.125, 0.625])
        XCTAssertEqual(BrightnessBar.seams(clamped), [0.125, 0.875])
    }

    func testZonesWithEverythingReachable() {
        let nits: [Double] = [1, 100, 900]
        let z = BrightnessBar.zones(nits: nits, reachable: 3, ceilingNits: 1000, mapping: PowerCurveMapping())
        XCTAssertEqual(z, [.dim, .native, .boost])
    }
}

final class HUDPlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let size = CGSize(width: 290, height: 58)

    func testCentredUnderAnchor() {
        let o = HUDPlacement.origin(size: size, screenFrame: screen, menuBarBottom: 945, anchorMidX: 1100)
        XCTAssertEqual(o.x, 1100 - 145)
        XCTAssertEqual(o.y, 945 - HUDPlacement.gap - 58)
    }

    func testFallsBackToRightEdge() {
        let o = HUDPlacement.origin(size: size, screenFrame: screen, menuBarBottom: 945, anchorMidX: nil)
        XCTAssertEqual(o.x + size.width, screen.maxX - HUDPlacement.margin)
    }

    func testStaysOnScreenNearTheEdge() {
        let right = HUDPlacement.origin(size: size, screenFrame: screen, menuBarBottom: 945, anchorMidX: 1500)
        XCTAssertEqual(right.x + size.width, screen.maxX - HUDPlacement.margin)
        let left = HUDPlacement.origin(size: size, screenFrame: screen, menuBarBottom: 945, anchorMidX: 10)
        XCTAssertEqual(left.x, screen.minX + HUDPlacement.margin)
    }

    func testSecondScreenOffset() {
        let second = CGRect(x: 1512, y: 200, width: 1920, height: 1080)
        let o = HUDPlacement.origin(size: size, screenFrame: second, menuBarBottom: 1256, anchorMidX: nil)
        XCTAssertEqual(o.x + size.width, second.maxX - HUDPlacement.margin)
        XCTAssertEqual(o.y, 1256 - HUDPlacement.gap - 58)
    }
}
