import CoreGraphics
import SpottiesKit

/// Shared step maths for the indicator and the menu slider.
enum BrightnessBar {
    /// The step one past the last reachable one still lands on the ceiling, so it is usable too.
    static func topStep(reachable: Int, steps: Int) -> Int {
        max(0, min(reachable, steps - 1))
    }

    /// Each step's zone as it would really show: only the top usable step is held to the ceiling, so steps past it
    /// keep their own zone and still read as the boost range that boost would open up.
    static func zones(nits: [Double], reachable: Int, ceilingNits: Double, mapping: BacklightMapping) -> [Zone] {
        let top = topStep(reachable: reachable, steps: nits.count)
        return nits.enumerated().map { i, n in
            Zones.output(forNits: n, ceilingNits: i == top ? ceilingNits : .infinity, mapping: mapping).zone
        }
    }

    static func symbol(for zone: Zone) -> String {
        switch zone {
        case .dim: "sun.min"
        case .native: "sun.max"
        case .boost: "sun.max.fill"
        }
    }

    static func step(atFraction x: Double, steps: Int, reachable: Int, lowest: Int = 0) -> Int {
        let s = Int((min(max(x, 0), 1) * Double(steps - 1)).rounded())
        return max(min(s, topStep(reachable: reachable, steps: steps)), lowest)
    }

    /// Where the zone changes, as track fractions halfway between the steps either side. Fed unclamped zones,
    /// these are the stock range's two ends.
    static func seams(_ zones: [Zone]) -> [Double] {
        guard zones.count > 1 else { return [] }
        return (1..<zones.count).filter { zones[$0] != zones[$0 - 1] }.map { (Double($0) - 0.5) / Double(zones.count - 1) }
    }

    /// The knob's centre (and the fill's end) along a track, keeping the whole knob on the track at both ends.
    static func knobCenter(fraction: Double, length: CGFloat, knob: CGFloat) -> CGFloat {
        knob / 2 + max(length - knob, 0) * CGFloat(min(max(fraction, 0), 1))
    }

    static func fraction(forStep step: Int, steps: Int) -> Double {
        guard steps > 1 else { return 0 }
        return min(max(Double(step) / Double(steps - 1), 0), 1)
    }
}

/// Where the indicator sits: under our menu bar icon, as macOS 27 puts its own under the matching icon.
enum HUDPlacement {
    static let gap: CGFloat = 8
    static let margin: CGFloat = 8

    static func origin(size: CGSize, screenFrame: CGRect, menuBarBottom: CGFloat, anchorMidX: CGFloat?) -> CGPoint {
        let lowest = screenFrame.minX + margin
        let highest = screenFrame.maxX - margin - size.width
        let x = anchorMidX.map { $0 - size.width / 2 } ?? highest
        return CGPoint(x: min(max(x, lowest), highest), y: menuBarBottom - gap - size.height)
    }
}
