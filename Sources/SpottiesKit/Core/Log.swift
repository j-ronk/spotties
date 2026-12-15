import Foundation
import os

/// Notice level so entries persist for `log show` after a hardware test. Only state changes are logged, never ticks.
public enum Log {
    public static let brightness = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Spotties", category: "brightness")
}
