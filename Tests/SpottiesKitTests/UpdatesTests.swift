import XCTest
@testable import SpottiesKit

final class UpdatesTests: XCTestCase {
    func testOnWithAKey() {
        XCTAssertTrue(Updates.isConfigured(["SUPublicEDKey": "/J7FA6xIETI5MsbU3SHPdkJuM5dgRhJK2qy5Z7O8V7s="]))
    }

    // A fork or a build before the key exists: Sparkle would refuse to start and show an error at launch.
    func testOffWithoutAKey() {
        XCTAssertFalse(Updates.isConfigured(nil))
        XCTAssertFalse(Updates.isConfigured([:]))
        XCTAssertFalse(Updates.isConfigured(["SUPublicEDKey": ""]))
        XCTAssertFalse(Updates.isConfigured(["SUPublicEDKey": "  "]))
        XCTAssertFalse(Updates.isConfigured(["SUPublicEDKey": 42]))
    }

    // An unset build setting reaches Info.plist as the literal $(NAME) when nothing expands it.
    func testOffWithAnUnexpandedSetting() {
        XCTAssertFalse(Updates.isConfigured(["SUPublicEDKey": "$(SPOTTIES_UPDATE_PUBLIC_KEY)"]))
    }
}
