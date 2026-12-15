import Foundation

public final class SettingsStore {
    static let key = "settings"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> SpottiesSettings {
        guard let data = defaults.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(SpottiesSettings.self, from: data) else { return SpottiesSettings() }
        return s
    }

    public func save(_ settings: SpottiesSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }
}
