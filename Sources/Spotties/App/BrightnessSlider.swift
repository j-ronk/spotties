import SpottiesKit
import SwiftUI

/// Control Centre's display slider: a thick capsule whose white fill carries the sun glyph at its left end (with extra dark on).
/// Past the usable top the track fades back, and below the usable bottom too: there the fill starts at the floor and
/// the glyph stays at the track's left end. The boost part of the fill picks up the indicator's warm tint.
struct BrightnessSlider: View {
    let step: Int
    let reachable: Int
    var lowest = 0
    let zones: [Zone]
    var enabled = true
    let onChange: (Int) -> Void

    @SwiftUI.Environment(\.colorScheme) private var scheme
    private let height: CGFloat = 24

    private var steps: Int { max(zones.count, 2) }
    private var top: Int { BrightnessBar.topStep(reachable: reachable, steps: steps) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let shown = min(step, top)
            let fill = x(BrightnessBar.fraction(forStep: shown, steps: steps), in: w)
            // Without a floor the fill covers the glyph from the left edge; with one it starts a capsule below it.
            let start = lowest > 0 ? x(BrightnessBar.fraction(forStep: lowest, steps: steps), in: w) - height : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(scheme == .dark ? 0.14 : 0.1))
                if top < steps - 1 {
                    // The steps the ceiling holds back stay visible but plainly out of reach.
                    let end = x(BrightnessBar.fraction(forStep: top, steps: steps), in: w)
                    Capsule().fill(.primary.opacity(0.06)).padding(.leading, end - height / 2)
                }
                if lowest > 0 {
                    // So do the ones the floor holds back.
                    Capsule().fill(.primary.opacity(0.06)).frame(width: start + height / 2)
                }
                Capsule()
                    .fill(fillStyle(start: start, end: fill, total: w))
                    .frame(width: max(fill - start, height))
                    .offset(x: start)
                    .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.12), radius: 1, y: 0.5)
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(white: 0.45))
                    .frame(width: height, height: height)
            }
            .animation(.easeOut(duration: 0.12), value: fill)
            .animation(.easeOut(duration: 0.12), value: start)
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                guard enabled else { return }
                // The exact inverse of x(_:in:), so the fill's edge stays under the pointer.
                let f = (g.location.x - height) / max(w - height, 1)
                let s = BrightnessBar.step(atFraction: f, steps: steps, reachable: reachable, lowest: lowest)
                if s != step { onChange(s) }
            })
        }
        .frame(height: height)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel("Brightness")
        .accessibilityValue("\(step + 1) of \(steps)")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction {
            case .increment: if step < top { onChange(step + 1) }
            case .decrement: if step > lowest { onChange(max(min(step - 1, top), lowest)) }
            @unknown default: break
            }
        }
    }

    /// The fill always covers the glyph, so its right edge runs from one capsule height to the full width.
    private func x(_ fraction: Double, in w: CGFloat) -> CGFloat {
        height + (w - height) * fraction
    }

    /// White, warming over the boost steps when the fill reaches them.
    private func fillStyle(start: CGFloat, end: CGFloat, total: CGFloat) -> AnyShapeStyle {
        let width = end - start
        guard let first = zones.firstIndex(of: .boost), min(step, top) >= first, width > 0 else { return AnyShapeStyle(Color.white) }
        let seam = (x(BrightnessBar.fraction(forStep: first - 1, steps: steps), in: total) - start) / width
        let warm = Color(red: 1, green: 0.86, blue: 0.45)
        return AnyShapeStyle(LinearGradient(stops: [
            .init(color: .white, location: 0), .init(color: .white, location: max(seam - 0.02, 0)),
            .init(color: warm, location: min(seam + 0.04, 1)), .init(color: warm, location: 1),
        ], startPoint: .leading, endPoint: .trailing))
    }
}
