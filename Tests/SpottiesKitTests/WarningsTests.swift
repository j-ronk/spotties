import XCTest
@testable import SpottiesKit

final class WarningsTests: XCTestCase {
    func testWarningsOrderAndCopy() {
        let all = Warnings.current(autoBrightnessOn: true, runningBundleIDs: ["com.apple.finder", "pro.betterdisplay.BetterDisplay"],
                                   tap: .denied, backlightAvailable: false)
        XCTAssertEqual(all, ["Turn off auto-brightness", "Quit other brightness apps", "Allow in Accessibility",
                             "Brightness control unavailable"])
    }

    func testNoWarningsWhenAllIsWell() {
        XCTAssertEqual(Warnings.current(autoBrightnessOn: false, runningBundleIDs: ["com.apple.finder"],
                                        tap: .running, backlightAvailable: true), [])
    }

    func testNoAutoBrightnessWarningWhenUnknown() {
        XCTAssertEqual(Warnings.current(autoBrightnessOn: nil, runningBundleIDs: [], tap: .running, backlightAvailable: true), [])
    }

    func testFailedTapAlsoAsksForAccessibility() {
        XCTAssertEqual(Warnings.current(autoBrightnessOn: false, runningBundleIDs: [], tap: .failed, backlightAvailable: true),
                       ["Allow in Accessibility"])
    }

    func testEachKnownBrightnessAppWarnsOnce() {
        for id in Warnings.otherBrightnessAppIDs {
            XCTAssertEqual(Warnings.current(autoBrightnessOn: false, runningBundleIDs: [id, "fyi.lunar.Lunar"],
                                            tap: .running, backlightAvailable: true), ["Quit other brightness apps"])
        }
    }
}
