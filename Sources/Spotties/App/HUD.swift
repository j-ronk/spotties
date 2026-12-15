import AppKit
import SpottiesKit
import SwiftUI

@MainActor
final class HUDModel: ObservableObject {
    @Published var step = 0
    @Published var reachable = 29
    @Published var lowest = 0
    @Published var zones: [Zone] = []
    @Published var zone: Zone = .native
    /// The stock range's two ends on the track, where the faint ticks go.
    @Published var seams: [Double] = []

    func update(from c: BrightnessController) {
        let zones = c.barZones
        if self.zones != zones { self.zones = zones }
        let seams = BrightnessBar.seams(c.stockZones)
        if self.seams != seams { self.seams = seams }
        if step != c.step { step = c.step }
        if reachable != c.reachableSteps { reachable = c.reachableSteps }
        if lowest != c.lowestStep { lowest = c.lowestStep }
        if zone != c.output.zone { zone = c.output.zone }
    }
}

extension BrightnessController {
    /// Each step's zone for the bar, with the top usable step held to the live ceiling.
    var barZones: [Zone] {
        BrightnessBar.zones(nits: (0..<config.steps).map { nits(forStep: $0) }, reachable: reachableSteps,
                            ceilingNits: ceilingNits, mapping: mapping)
    }

    /// Each step's own zone, ignoring the ceiling: where macOS's own range starts and ends.
    var stockZones: [Zone] {
        BrightnessBar.zones(nits: (0..<config.steps).map { nits(forStep: $0) }, reachable: config.steps,
                            ceilingNits: .infinity, mapping: mapping)
    }
}

/// The brightness indicator, after macOS 27's own: a Liquid Glass capsule under our menu bar icon with a filled sun
/// and a thin slider with a pill knob. Rapid presses reuse the panel and push the fade back; a gliding level keeps
/// it updating.
@MainActor
final class HUD {
    /// Measured off 2x hardware captures of the stock indicator on macOS 27.2.
    static let size = CGSize(width: 308, height: 65)
    /// Room around the capsule for the glass's own shadow, which the panel would otherwise clip.
    private static let inset: CGFloat = 24
    private static let hold: TimeInterval = 1.5

    private let model = HUDModel()
    private var panel: NSPanel?
    private var fade: DispatchWorkItem?
    private var showing = false
    /// Bumped on every show, so a fade that a new press interrupted doesn't order the panel out afterwards.
    private var generation = 0

    func show(_ controller: BrightnessController, on screen: NSScreen?) {
        model.update(from: controller)
        guard let screen = screen ?? NSScreen.main else { return }
        let panel = self.panel ?? makePanel()
        // An auto-hidden menu bar or a full-screen app leaves no menu bar in visibleFrame; keep clear of it anyway.
        let menuBarBottom = min(screen.visibleFrame.maxY, screen.frame.maxY - NSStatusBar.system.thickness)
        let o = HUDPlacement.origin(size: Self.size, screenFrame: screen.frame,
                                    menuBarBottom: menuBarBottom, anchorMidX: Self.anchorMidX(on: screen))
        panel.setFrameOrigin(NSPoint(x: o.x - Self.inset, y: o.y - Self.inset))
        if !showing {
            showing = true
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        hold(panel)
    }

    /// Follows the controller while the indicator is up, so an animated change draws every step it passes,
    /// and holds it up for as long as the level keeps moving.
    func refresh(_ controller: BrightnessController) {
        guard showing, let panel else { return }
        let before = model.step
        model.update(from: controller)
        if model.step != before { hold(panel) }
    }

    /// Brings the panel fully up (also out of a fade already under way) and restarts the countdown to fading.
    private func hold(_ panel: NSPanel) {
        fade?.cancel()
        generation += 1
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        fade = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hold, execute: work)
    }

    private func hide() {
        guard let panel else { return }
        let started = generation
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.35
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == started else { return }
                self.showing = false
                self.panel?.orderOut(nil)
            }
        })
    }

    /// Our status item's centre, when it's in this screen's menu bar. macOS hides it behind the notch or in a
    /// crowded bar sometimes; then the indicator falls back to the right end, where the system puts its own.
    /// The status item's window is found by its private class name, so a rename only costs the fallback.
    private static func anchorMidX(on screen: NSScreen) -> CGFloat? {
        let item = NSApp.windows.first { $0.className.contains("StatusBarWindow") && $0.isVisible }
        guard let frame = item?.frame, frame.width > 0, screen.frame.contains(NSPoint(x: frame.midX, y: frame.midY))
        else { return nil }
        return frame.midX
    }

    private func makePanel() -> NSPanel {
        let size = NSSize(width: Self.size.width + Self.inset * 2, height: Self.size.height + Self.inset * 2)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the boost overlay, so the HUD itself isn't multiplied.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // The system's own glass, the same view AppKit's Liquid Glass controls use, with the content inside it.
        let glass = NSGlassEffectView(frame: NSRect(x: Self.inset, y: Self.inset, width: Self.size.width,
                                                    height: Self.size.height))
        // Clear, not regular: the stock capsule lenses what's behind it crisply under a bright rim, where regular
        // glass frosts it flat. Its inner "well" and lower band in captures are that lensed background, not chrome.
        glass.style = .clear
        glass.cornerRadius = Self.size.height / 2
        let host = NSHostingView(rootView: HUDView(model: model))
        host.frame = glass.bounds
        host.autoresizingMask = [.width, .height]
        glass.contentView = host
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.addSubview(glass)
        panel.contentView = container
        self.panel = panel
        return panel
    }
}

struct HUDView: View {
    @ObservedObject var model: HUDModel
    /// Offscreen renders can't draw Liquid Glass, so they get a flat stand-in of the same shape.
    var standIn = false
    @SwiftUI.Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 25, weight: .bold))
                .frame(width: 32, height: 32)
                .padding(.leading, 20.5)
            HUDTrack(model: model)
                .padding(.leading, 9.5)
                .padding(.trailing, 31)
        }
        // The stock glyph and fill are pure white on dark glass, brighter than the label colour.
        .foregroundStyle(scheme == .dark ? Color.white : Color.black.opacity(0.85))
        .frame(width: HUD.size.width, height: HUD.size.height)
        .background { if standIn { GlassStandIn() } }
        .accessibilityElement()
        .accessibilityLabel("Brightness")
        .accessibilityValue(model.zones.isEmpty ? "" : "\(model.step + 1) of \(model.zones.count)")
    }
}

/// The stock thin track with a white fill and pill knob, run across every Spotties step. Faint ticks mark where
/// macOS's own range starts and ends; the fill warms while boosted; steps the ceiling or floor holds back fade out.
private struct HUDTrack: View {
    @ObservedObject var model: HUDModel
    @SwiftUI.Environment(\.colorScheme) private var scheme

    private let thickness: CGFloat = 4
    private let knob = CGSize(width: 18, height: 14)
    /// Deeper on light glass, where a pale yellow fill would vanish.
    private var warm: Color { scheme == .dark ? Color(red: 1, green: 0.8, blue: 0.3) : Color(red: 0.95, green: 0.6, blue: 0.05) }

    private var steps: Int { max(model.zones.count, 2) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let top = BrightnessBar.topStep(reachable: model.reachable, steps: steps)
            let at = { (f: Double) in BrightnessBar.knobCenter(fraction: f, length: w, knob: knob.width) }
            let x = at(BrightnessBar.fraction(forStep: min(model.step, top), steps: steps))
            let reach = top < steps - 1 ? at(BrightnessBar.fraction(forStep: top, steps: steps)) : w
            // The fill starts at the floor, so the steps below it show the same faded track as those past the top.
            let start = model.lowest > 0 ? at(BrightnessBar.fraction(forStep: model.lowest, steps: steps)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1)).frame(height: thickness)
                Capsule().fill(.primary.opacity(0.25)).frame(width: reach - start, height: thickness).offset(x: start)
                ForEach(model.seams, id: \.self) { f in
                    Capsule().fill(.primary.opacity(0.22)).frame(width: 1, height: 6).offset(x: at(f) - 0.5)
                }
                Capsule().fill(model.zone == .boost ? AnyShapeStyle(warm) : AnyShapeStyle(.foreground))
                    .frame(width: max(x - start, 0), height: thickness)
                    .offset(x: start)
                Capsule()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                    .frame(width: knob.width, height: knob.height)
                    .offset(x: x - knob.width / 2)
            }
            .frame(height: geo.size.height)
            // Matches the engine's 0.2 s smoothstep glide, so the knob moves with the screen.
            .animation(.easeInOut(duration: 0.2), value: x)
            .animation(.easeInOut(duration: 0.2), value: model.zone)
        }
    }
}

/// A flat approximation of the glass capsule and its bright rim, for offscreen renders only. It checks shape and
/// layout; the real clear glass lenses whatever is behind it, which no offscreen render can show.
private struct GlassStandIn: View {
    @SwiftUI.Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        // A path, not Capsule: offscreen caching draws a Capsule's stroke with stray straight edges.
        let shape = RoundedRectangle(cornerRadius: HUD.size.height / 2, style: .circular)
        shape
            .fill(dark ? Color(red: 0.16, green: 0.17, blue: 0.22).opacity(0.9) : Color(white: 0.93).opacity(0.85))
            .overlay(shape.inset(by: 1).stroke(dark ? Color.white.opacity(0.35) : Color.white.opacity(0.9), lineWidth: 2))
            .overlay(shape.inset(by: 2.5).stroke(.black.opacity(dark ? 0.35 : 0.08), lineWidth: 1))
    }
}
