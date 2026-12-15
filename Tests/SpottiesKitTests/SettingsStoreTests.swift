import XCTest
@testable import SpottiesKit

final class SettingsStoreTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suite = "spotties-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testSettingsRoundTrip() {
        let store = SettingsStore(defaults: defaults)
        var s = SpottiesSettings()
        s.boostAllowed = false
        s.boostOnBattery = false
        s.extraDarkAllowed = false
        store.save(s)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), s)
    }

    func testDefaultsWhenEmptyOrCorrupt() {
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), SpottiesSettings())
        defaults.set(Data("nope".utf8), forKey: SettingsStore.key)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), SpottiesSettings())
    }

    /// 0.1.0 saved only the two boost keys; upgrading must keep them and turn extra dark on.
    func testDecodesSettingsSavedBy010() throws {
        defaults.set(Data(#"{"boostAllowed":false,"boostOnBattery":false}"#.utf8), forKey: SettingsStore.key)
        let s = SettingsStore(defaults: defaults).load()
        XCTAssertFalse(s.boostAllowed)
        XCTAssertFalse(s.boostOnBattery)
        XCTAssertTrue(s.extraDarkAllowed)
    }

    func testExtraDarkDefaultsOn() {
        XCTAssertTrue(SpottiesSettings().extraDarkAllowed)
    }
}
