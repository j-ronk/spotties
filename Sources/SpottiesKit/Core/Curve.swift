import Foundation

public struct CurveConfig: Equatable {
    public var steps = 29
    /// Dim steps run 0...stockMinStep, normal steps on to stockMaxStep, boost steps above it.
    public var stockMinStep = 5
    public var stockMaxStep = 23
    public var floorNits = 0.3
    public var stockMinNits = PowerCurveMapping.stockMinNits
    public var sdrMaxNits = 500.0
    public var maxBoostNits = 1000.0

    public init() {}
}

/// Equal steps in log luminance within each of three ranges (dim, normal, boost), each with its own constant ratio,
/// so the dim and boost ends get fewer, coarser steps than a single curve would give them.
public enum Curve {
    /// Segment knots as (level, nits), from the floor up to the boost ceiling.
    private static func knots(_ c: CurveConfig) -> [(level: Double, nits: Double)] {
        let d = Double(c.steps - 1)
        return [(0, c.floorNits), (Double(c.stockMinStep) / d, c.stockMinNits),
                (Double(c.stockMaxStep) / d, c.sdrMaxNits), (1, c.maxBoostNits)]
    }

    public static func nits(forLevel level: Double, _ c: CurveConfig) -> Double {
        let l = clamp01(level), k = knots(c)
        let i = (1..<k.count).first { l <= k[$0].level } ?? k.count - 1
        let t = (l - k[i - 1].level) / (k[i].level - k[i - 1].level)
        return k[i - 1].nits * pow(k[i].nits / k[i - 1].nits, t)
    }

    public static func level(forNits nits: Double, _ c: CurveConfig) -> Double {
        guard nits > 0 else { return 0 }
        let k = knots(c)
        let i = (1..<k.count).first { nits <= k[$0].nits } ?? k.count - 1
        let t = log(nits / k[i - 1].nits) / log(k[i].nits / k[i - 1].nits)
        return clamp01(k[i - 1].level + t * (k[i].level - k[i - 1].level))
    }

    public static func level(forStep step: Int, _ c: CurveConfig) -> Double {
        Double(min(max(step, 0), c.steps - 1)) / Double(c.steps - 1)
    }

    public static func nearestStep(forLevel level: Double, _ c: CurveConfig) -> Int {
        Int((clamp01(level) * Double(c.steps - 1)).rounded())
    }

    static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
}
