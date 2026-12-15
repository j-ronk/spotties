import XCTest
@testable import SpottiesKit

final class ZonesTests: XCTestCase {
    let mapping = PowerCurveMapping(minNits: 2, maxNits: 500, exponent: 2.2)

    private func effective(_ o: Output) -> Double {
        mapping.nits(forBacklight: o.backlight) * o.dimFactor * o.boostFactor
    }

    func testDimZone() {
        let o = Zones.output(forNits: 0.3, ceilingNits: 1000, mapping: mapping)
        XCTAssertEqual(o.zone, .dim)
        XCTAssertEqual(o.backlight, mapping.minBacklight, accuracy: 1e-9)
        XCTAssertEqual(o.dimFactor, 0.15, accuracy: 1e-9)
        XCTAssertEqual(o.boostFactor, 1)
    }

    func testNativeZone() {
        let o = Zones.output(forNits: 100, ceilingNits: 1000, mapping: mapping)
        XCTAssertEqual(o.zone, .native)
        XCTAssertEqual(o.dimFactor, 1)
        XCTAssertEqual(o.boostFactor, 1)
        XCTAssertGreaterThan(o.backlight, 0)
        XCTAssertLessThan(o.backlight, 1)
        XCTAssertEqual(effective(o), 100, accuracy: 1e-6)
    }

    func testBoostZone() {
        let o = Zones.output(forNits: 800, ceilingNits: 1000, mapping: mapping)
        XCTAssertEqual(o.zone, .boost)
        XCTAssertEqual(o.backlight, 1)
        XCTAssertEqual(o.boostFactor, 1.6, accuracy: 1e-9)
        XCTAssertEqual(o.dimFactor, 1)
    }

    func testBoostClampsToCeiling() {
        let o = Zones.output(forNits: 1000, ceilingNits: 700, mapping: mapping)
        XCTAssertEqual(o.boostFactor, 1.4, accuracy: 1e-9)
    }

    func testCeilingAtSDRMaxGivesNativeMax() {
        let o = Zones.output(forNits: 900, ceilingNits: 500, mapping: mapping)
        XCTAssertEqual(o.zone, .native)
        XCTAssertEqual(o.backlight, 1, accuracy: 1e-9)
        XCTAssertEqual(o.boostFactor, 1)
    }

    func testContinuityAtBoundaries() {
        for boundary in [mapping.minNits, mapping.maxNits] {
            for n in [boundary * 0.995, boundary, boundary * 1.005] {
                let o = Zones.output(forNits: n, ceilingNits: 1000, mapping: mapping)
                XCTAssertEqual(effective(o), n, accuracy: n * 0.01, "at \(n)")
            }
        }
    }

    func testMappingRoundTrip() {
        for n in [2.0, 3, 50, 250, 500] {
            XCTAssertEqual(mapping.nits(forBacklight: mapping.backlight(forNits: n)), n, accuracy: 1e-6)
        }
    }
}
