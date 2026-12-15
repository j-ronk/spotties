import CoreGraphics
import XCTest
@testable import SpottiesKit

final class KeyTapTests: XCTestCase {
    let systemDefined = CGEventType(rawValue: 14)!

    private func data1(key: Int, state: Int, repeat r: Bool = false) -> Int {
        (key << 16) | (state << 8) | (r ? 1 : 0)
    }

    func testDecodeUpDown() {
        let up = BrightnessKeyTap.decode(type: systemDefined, subtype: 8, data1: data1(key: 2, state: 0xA))
        XCTAssertEqual(up?.key, .up)
        XCTAssertEqual(up?.isDown, true)
        let down = BrightnessKeyTap.decode(type: systemDefined, subtype: 8, data1: data1(key: 3, state: 0xA, repeat: true))
        XCTAssertEqual(down?.key, .down)
        XCTAssertEqual(down?.isDown, true)
    }

    func testDecodeKeyUpFlag() {
        let up = BrightnessKeyTap.decode(type: systemDefined, subtype: 8, data1: data1(key: 2, state: 0xB))
        XCTAssertEqual(up?.key, .up)
        XCTAssertEqual(up?.isDown, false)
    }

    func testIgnoresOtherSubtypes() {
        XCTAssertNil(BrightnessKeyTap.decode(type: systemDefined, subtype: 7, data1: data1(key: 2, state: 0xA)))
        XCTAssertNil(BrightnessKeyTap.decode(type: .keyDown, subtype: 8, data1: data1(key: 2, state: 0xA)))
    }

    func testIgnoresVolumeKeys() {
        XCTAssertNil(BrightnessKeyTap.decode(type: systemDefined, subtype: 8, data1: data1(key: 0, state: 0xA)))
        XCTAssertNil(BrightnessKeyTap.decode(type: systemDefined, subtype: 8, data1: data1(key: 1, state: 0xA)))
    }

    func testDeniedWhenUntrusted() {
        var pressed: [BrightnessKey] = []
        let tap = BrightnessKeyTap(isTrusted: { false }) { pressed.append($0) }
        XCTAssertEqual(tap.start(), .denied)
        XCTAssertFalse(tap.isInstalled)
        tap.stop()
        XCTAssertTrue(pressed.isEmpty)
    }

    /// MonitorControl's MediaKeyTap also catches the brightness keys as plain key-downs (keycodes 144 and 145).
    /// Letting those through is what lets macOS move the backlight and show its own HUD.
    func testDecodesBrightnessKeyCodes() {
        XCTAssertEqual(BrightnessKeyTap.decodeKeyCode(144), .up)
        XCTAssertEqual(BrightnessKeyTap.decodeKeyCode(145), .down)
        XCTAssertNil(BrightnessKeyTap.decodeKeyCode(122))
    }

    func testOnePressSeenTwiceStepsOnce() {
        var d = KeyDeduper()
        XCTAssertTrue(d.shouldAct(.up, source: .systemDefined, at: 1.000))
        XCTAssertFalse(d.shouldAct(.up, source: .keyCode, at: 1.004))
        XCTAssertTrue(d.shouldAct(.up, source: .systemDefined, at: 1.040), "auto-repeat from the same source always acts")
        XCTAssertFalse(d.shouldAct(.up, source: .keyCode, at: 1.041))
    }

    func testOtherKeyOrLaterPressActs() {
        var d = KeyDeduper()
        XCTAssertTrue(d.shouldAct(.up, source: .keyCode, at: 1.0))
        XCTAssertTrue(d.shouldAct(.down, source: .systemDefined, at: 1.005))
        XCTAssertTrue(d.shouldAct(.down, source: .keyCode, at: 1.100))
    }

    /// The prompt is what adds Spotties to the Accessibility list; without it the user has to add it with +.
    func testPromptsOnlyWhenUntrusted() {
        var prompts = 0
        BrightnessKeyTap.requestAccessIfNeeded(isTrusted: { false }, prompt: { prompts += 1 })
        XCTAssertEqual(prompts, 1)
        BrightnessKeyTap.requestAccessIfNeeded(isTrusted: { true }, prompt: { prompts += 1 })
        XCTAssertEqual(prompts, 1)
    }
}
