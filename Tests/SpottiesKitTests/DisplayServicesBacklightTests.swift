import XCTest
@testable import SpottiesKit

/// Read-only against the real panel: never call write() here.
final class DisplayServicesBacklightTests: XCTestCase {
    func testBuiltinDisplayFound() {
        XCTAssertNotNil(Builtin.displayID)
    }

    func testReadReturnsUnitValue() throws {
        let device = try XCTUnwrap(DisplayServicesBacklight())
        let value = try XCTUnwrap(device.read())
        XCTAssertGreaterThanOrEqual(value, 0)
        XCTAssertLessThanOrEqual(value, 1)
    }

    func testUnknownDisplayReadsNil() throws {
        let device = try XCTUnwrap(DisplayServicesBacklight(displayID: 0xDEAD))
        XCTAssertNil(device.read())
    }

    func testAmbientCompensationReadable() {
        XCTAssertNotNil(DisplayServicesBacklight()?.autoBrightnessEnabled)
    }
}
