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
        store.save(s)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), s)
    }

    func testDefaultsWhenEmptyOrCorrupt() {
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), SpottiesSettings())
        defaults.set(Data("nope".utf8), forKey: SettingsStore.key)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), SpottiesSettings())
    }
}
