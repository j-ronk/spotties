import Foundation

public enum Updates {
    /// Updates run only when the build carries Sparkle's public key. Without one, Sparkle would refuse to start and
    /// show an error at launch, so a fork, or a build made before the key exists, has no updater at all.
    public static func isConfigured(_ info: [String: Any]?) -> Bool {
        guard let key = info?["SUPublicEDKey"] as? String else { return false }
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && !trimmed.hasPrefix("$(")
    }
}
