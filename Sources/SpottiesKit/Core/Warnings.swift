import Foundation

public enum Warnings {
    // Apps known to drive the same backlight, gamma table or brightness keys.
    public static let otherBrightnessAppIDs: Set<String> = [
        "pro.betterdisplay.BetterDisplay", "fyi.lunar.Lunar", "app.monitorcontrol.MonitorControl",
    ]
    public static let accessibility = "Allow in Accessibility"

    public static func current(autoBrightnessOn: Bool?, runningBundleIDs: [String], tap: TapStatus,
                               backlightAvailable: Bool) -> [String] {
        var out: [String] = []
        if autoBrightnessOn == true { out.append("Turn off auto-brightness") }
        if runningBundleIDs.contains(where: otherBrightnessAppIDs.contains) { out.append("Quit other brightness apps") }
        if tap != .running { out.append(accessibility) }
        if !backlightAvailable { out.append("Brightness control unavailable") }
        return out
    }
}
