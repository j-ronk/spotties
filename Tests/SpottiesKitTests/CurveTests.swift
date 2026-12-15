import XCTest
@testable import SpottiesKit

final class CurveTests: XCTestCase {
    let c = CurveConfig()

    private func stepNits() -> [Double] {
        (0..<c.steps).map { Curve.nits(forLevel: Curve.level(forStep: $0, c), c) }
    }

    func testEndpoints() {
        let n = stepNits()
        XCTAssertEqual(c.steps, 29)
        XCTAssertEqual(n[0], 0.3, accuracy: 1e-9)
        XCTAssertEqual(n[5], 4, accuracy: 1e-9)
        XCTAssertEqual(n[5], PowerCurveMapping().minNits, accuracy: 1e-9)
        XCTAssertEqual(n[23], 500, accuracy: 1e-9)
        XCTAssertEqual(n[28], 1000, accuracy: 1e-9)
    }

    func testDimAndBoostSteps() {
        let n = stepNits()
        for (i, want) in [0.502, 0.843, 1.419, 2.383].enumerated() { XCTAssertEqual(n[1 + i], want, accuracy: 0.005) }
        for (i, want) in [574.35, 659.75, 757.86, 870.55].enumerated() { XCTAssertEqual(n[24 + i], want, accuracy: 0.005) }
    }

    func testMonotonic() {
        let n = stepNits()
        for i in 1..<n.count { XCTAssertGreaterThan(n[i], n[i - 1]) }
    }

    func testRoundTrip() {
        for level in [0, 0.37, 5.0 / 28, 23.0 / 28, 0.9, 1] {
            XCTAssertEqual(Curve.level(forNits: Curve.nits(forLevel: level, c), c), level, accuracy: 1e-9)
        }
    }

    func testEqualLogRatiosPerRange() {
        let n = stepNits()
        for (range, ratio) in [(1...5, pow(4 / 0.3, 0.2)), (6...23, pow(125.0, 1.0 / 18)), (24...28, pow(2, 0.2))] {
            for i in range { XCTAssertEqual(n[i] / n[i - 1], ratio, accuracy: 1e-9) }
        }
    }

    func testContinuousAndIncreasingAcrossBreaks() {
        for k in [5.0 / 28, 23.0 / 28] {
            XCTAssertEqual(Curve.nits(forLevel: k - 1e-12, c), Curve.nits(forLevel: k + 1e-12, c), accuracy: 1e-6)
        }
        var last = 0.0
        for i in 0...1000 {
            let v = Curve.nits(forLevel: Double(i) / 1000, c)
            XCTAssertGreaterThan(v, last)
            last = v
        }
    }

    func testLowEndGradual() {
        let n = stepNits()
        XCTAssertLessThan(n[1] - n[0], 0.25)
    }

    func testClamping() {
        XCTAssertEqual(Curve.nits(forLevel: -1, c), 0.3, accuracy: 1e-9)
        XCTAssertEqual(Curve.nits(forLevel: 2, c), 1000, accuracy: 1e-9)
        XCTAssertEqual(Curve.level(forNits: 0.01, c), 0, accuracy: 1e-9)
        XCTAssertEqual(Curve.level(forNits: 5000, c), 1, accuracy: 1e-9)
        XCTAssertEqual(Curve.nearestStep(forLevel: -1, c), 0)
        XCTAssertEqual(Curve.nearestStep(forLevel: 2, c), 28)
    }
}
