import CoreGraphics
import XCTest
@testable import SpottiesKit

/// Pure table maths only: no real gamma writes on the dev machine.
final class GammaTableTests: XCTestCase {
    let ramp: [CGGammaValue] = [0, 0.25, 0.5, 0.75, 1]

    func testScaleHalf() {
        XCTAssertEqual(GammaTable.scaled(ramp, by: 0.5), [0, 0.125, 0.25, 0.375, 0.5])
    }

    func testFactorOneIdentity() {
        XCTAssertEqual(GammaTable.scaled(ramp, by: 1), ramp)
    }

    func testClampsToUnit() {
        XCTAssertEqual(GammaTable.scaled([0.8, 1.2], by: 1), [0.8, 1])
        XCTAssertEqual(GammaTable.scaled(ramp, by: 3), ramp)
        XCTAssertEqual(GammaTable.scaled([-0.1], by: 0.5), [0])
    }

    func testFactorZeroFloorsAtSmallEpsilon() {
        let out = GammaTable.scaled([1], by: 0)
        XCTAssertEqual(Double(out[0]), GammaTable.minimumFactor, accuracy: 1e-6)
        XCTAssertEqual(GammaTable.minimumFactor, 0.02)
    }

    func testIdentityRampForMissingTable() {
        let r = GammaTable.identity(count: 3)
        XCTAssertEqual(r, [0, 0.5, 1])
    }

    func testLiftGoesAboveOne() {
        XCTAssertEqual(GammaTable.lifted(ramp, by: 1.5), [0, 0.375, 0.75, 1.125, 1.5])
    }

    func testLiftNeverDims() {
        XCTAssertEqual(GammaTable.lifted(ramp, by: 0.5), ramp)
        XCTAssertEqual(GammaTable.lifted([-0.1, 0.5], by: 2), [0, 1])
    }

    /// A table captured mid-fade (sleep, lock) would leave dim and boost scaling a dark baseline.
    func testFadedOutTableFallsBackToIdentity() {
        let dark: [CGGammaValue] = [0, 0.05, 0.1]
        XCTAssertEqual(GammaTable.baseline(red: dark, green: dark, blue: dark).red, GammaTable.identity(count: 256))
        let ok: [CGGammaValue] = [0, 0.5, 0.98]
        XCTAssertEqual(GammaTable.baseline(red: ok, green: dark, blue: dark).red, ok)
    }

    func testDriftIsJudgedOnTheTopEntry() {
        XCTAssertFalse(GammaTable.drifted(expected: [0, 1.59], current: [0, 1.592]))
        XCTAssertTrue(GammaTable.drifted(expected: [0, 1.59], current: [0, 1.0]))
        XCTAssertFalse(GammaTable.drifted(expected: [], current: [1]))
    }
}
