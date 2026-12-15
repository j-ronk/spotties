import Foundation

public enum Warnings {
    public static let betterDisplayBundleID = "pro.betterdisplay.BetterDisplay"
    public static let accessibility = "Allow in Accessibility"

    public static func current(autoBrightnessOn: Bool?, runningBundleIDs: [String], tap: TapStatus,
                               backlightAvailable: Bool) -> [String] {
        var out: [String] = []
        if autoBrightnessOn == true { out.append("Turn off auto-brightness") }
        if runningBundleIDs.contains(betterDisplayBundleID) { out.append("Quit BetterDisplay") }
        if tap != .running { out.append(accessibility) }
        if !backlightAvailable { out.append("Brightness control unavailable") }
        return out
    }
}
