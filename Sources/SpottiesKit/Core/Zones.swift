import Foundation

public enum Zone: Equatable { case dim, native, boost }

public struct Output: Equatable {
    public var backlight: Double
    public var dimFactor: Double
    public var boostFactor: Double
    public var zone: Zone

    public init(backlight: Double, dimFactor: Double, boostFactor: Double, zone: Zone) {
        self.backlight = backlight
        self.dimFactor = dimFactor
        self.boostFactor = boostFactor
        self.zone = zone
    }
}

public protocol BacklightMapping {
    var minNits: Double { get }
    var maxNits: Double { get }
    func backlight(forNits: Double) -> Double
    func nits(forBacklight: Double) -> Double
}

/// Approximate panel response: nits = min + (max - min) * t^exponent, t = backlight rescaled from minBacklight...1.
public struct PowerCurveMapping: BacklightMapping, Equatable {
    /// Stock's lowest brightness; the curve puts its last dim step here.
    public static let stockMinNits = 4.0
    public var minNits: Double
    public var maxNits: Double
    public var exponent: Double
    /// Lowest backlight value we ever write. 0 can switch the panel off, and a black screen is the one outcome we never risk.
    public var minBacklight: Double

    /// Defaults come from a read-only probe: at stock's lowest key step (0.0625) DisplayServices reports 0.8 % linear, about 4 nits.
    public init(minNits: Double = PowerCurveMapping.stockMinNits, maxNits: Double = 500, exponent: Double = 2.2, minBacklight: Double = 0.0625) {
        self.minNits = minNits
        self.maxNits = maxNits
        self.exponent = exponent
        self.minBacklight = minBacklight
    }

    public func nits(forBacklight b: Double) -> Double {
        guard b > minBacklight else { return minNits }
        let t = (min(b, 1) - minBacklight) / (1 - minBacklight)
        return minNits + (maxNits - minNits) * pow(t, exponent)
    }

    public func backlight(forNits n: Double) -> Double {
        guard n > minNits else { return minBacklight }
        let t = pow((min(n, maxNits) - minNits) / (maxNits - minNits), 1 / exponent)
        return minBacklight + (1 - minBacklight) * t
    }
}

public enum Zones {
    public static func output(forNits nits: Double, ceilingNits: Double, mapping: BacklightMapping) -> Output {
        let n = min(nits, ceilingNits)
        if n < mapping.minNits {
            return Output(backlight: mapping.backlight(forNits: mapping.minNits), dimFactor: n / mapping.minNits,
                          boostFactor: 1, zone: .dim)
        }
        if n <= mapping.maxNits {
            return Output(backlight: mapping.backlight(forNits: n), dimFactor: 1, boostFactor: 1, zone: .native)
        }
        return Output(backlight: 1, dimFactor: 1, boostFactor: n / mapping.maxNits, zone: .boost)
    }
}
