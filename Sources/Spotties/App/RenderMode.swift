import AppKit
import SpottiesKit
import SwiftUI

/// `Spotties --render <dir>`: offscreen PNGs of the indicator, the menu panel, the menu bar icons and the app icon,
/// in light and dark, then exit. No model is built, so nothing touches the display or the menu bar.
@MainActor enum RenderMode {
    static var outputDirectory: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--render") else { return nil }
        let path = i + 1 < args.count ? args[i + 1] : "build/render"
        return URL(fileURLWithPath: path).standardizedFileURL
    }

    static var isActive: Bool { outputDirectory != nil }

    /// Returns false if any PNG couldn't be written, so `run.sh --render` fails loudly instead of leaving gaps.
    static func run(to dir: URL) async -> Bool {
        failures = 0
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("render: can't create \(dir.path): \(error)\n".utf8))
            return false
        }

        for limited in [false, true] {
            for step in [0, 3, 5, 14, 23, 28] {
                let f = Fixture(step: step, boost: !limited)
                let model = HUDModel()
                model.step = f.step
                model.reachable = f.reachable
                model.zones = f.zones
                model.zone = f.zone
                model.seams = f.seams
                await save(HUDBackdrop { HUDView(model: model, standIn: true) },
                           "hud-step\(step)-\(limited ? "limited" : "full")", in: dir)
            }
        }
        // Both switches off: the stock range, with each held-back end faded.
        for step in [5, 14] {
            let f = Fixture(step: step, boost: false, extraDark: false)
            let model = HUDModel()
            model.step = f.step
            model.reachable = f.reachable
            model.lowest = f.lowest
            model.zones = f.zones
            model.zone = f.zone
            model.seams = f.seams
            await save(HUDBackdrop { HUDView(model: model, standIn: true) }, "hud-step\(step)-stock", in: dir)
        }

        let base = Fixture(step: 20, boost: true)
        await save(panel(base.menu()), "menu-normal", in: dir)
        await save(panel(Fixture(step: 3, boost: true).menu()), "menu-dim", in: dir)
        await save(panel(Fixture(step: 28, boost: true).menu()), "menu-boost", in: dir)
        await save(panel(Fixture(step: 28, boost: false).menu()), "menu-limited", in: dir)
        await save(panel(Fixture(step: 5, boost: true, extraDark: false).menu()), "menu-no-extra-dark", in: dir)
        await save(panel(Fixture(step: 14, boost: false, extraDark: false).menu()), "menu-stock", in: dir)
        await save(panel(Fixture(step: 28, boost: true, extraDark: false).menu()), "menu-no-extra-dark-boost", in: dir)
        var warned = base.menu()
        warned.warnings = Warnings.current(autoBrightnessOn: true, runningBundleIDs: ["fyi.lunar.Lunar"],
                                           tap: .denied, backlightAvailable: true)
        await save(panel(warned), "menu-warnings", in: dir)
        var unavailable = Fixture(step: 0, boost: true).menu()
        unavailable.available = false
        unavailable.warnings = Warnings.current(autoBrightnessOn: nil, runningBundleIDs: [], tap: .running,
                                                backlightAvailable: false)
        await save(panel(unavailable), "menu-unavailable", in: dir)

        await save(MenuBarStrip(), "menubar-icons", in: dir)
        await saveAppIcon(to: dir.appendingPathComponent("app-icon.png"))
        return failures == 0
    }

    private static var failures = 0

    private static func panel(_ state: MenuState) -> some View {
        MenuPanel(state: state, actions: MenuActions()).padding(.vertical, 6)
    }

    /// A step on the real curve, with boost on (ceiling 1000 nits) or off (500), and extra dark on (floor step 0)
    /// or off (stock's lowest step).
    private struct Fixture {
        let step: Int
        let reachable: Int
        let lowest: Int
        let zones: [Zone]
        let zone: Zone
        let seams: [Double]
        let boost: Bool
        let extraDark: Bool

        init(step: Int, boost: Bool, extraDark: Bool = true) {
            let config = CurveConfig()
            let mapping = PowerCurveMapping()
            let ceiling = boost ? config.maxBoostNits : config.sdrMaxNits
            let nits = (0..<config.steps).map { Curve.nits(forLevel: Curve.level(forStep: $0, config), config) }
            self.step = step
            self.boost = boost
            self.extraDark = extraDark
            lowest = extraDark ? 0 : config.stockMinStep
            reachable = nits.filter { $0 <= ceiling * (1 + 1e-9) }.count
            zones = BrightnessBar.zones(nits: nits, reachable: reachable, ceilingNits: ceiling, mapping: mapping)
            seams = BrightnessBar.seams(BrightnessBar.zones(nits: nits, reachable: config.steps,
                                                            ceilingNits: .infinity, mapping: mapping))
            zone = Zones.output(forNits: nits[step], ceilingNits: ceiling, mapping: mapping).zone
        }

        func menu() -> MenuState {
            MenuState(step: step, reachable: reachable, lowest: lowest, zones: zones, zone: zone,
                      extraDarkAllowed: extraDark, boostAllowed: boost,
                      boostOnBattery: false, openAtLogin: true, updates: true)
        }
    }

    private static func save(_ view: some View, _ name: String, in dir: URL) async {
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            let url = dir.appendingPathComponent("\(name)-\(suffix).png")
            guard let rep = await snapshot(view, scheme),
                  let png = rep.representation(using: .png, properties: [:]) else {
                FileHandle.standardError.write(Data("render: \(name)-\(suffix) produced no image\n".utf8))
                failures += 1
                continue
            }
            write(png, to: url)
        }
    }

    private static func saveAppIcon(to url: URL) async {
        let size = NSSize(width: 512, height: 512)
        guard let image = NSApp.applicationIconImage,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            FileHandle.standardError.write(Data("render: app icon unavailable\n".utf8))
            failures += 1
            return
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { failures += 1; return }
        write(png, to: url)
    }

    private static func write(_ png: Data, to url: URL) {
        do {
            try png.write(to: url)
            print(url.path)
        } catch {
            FileHandle.standardError.write(Data("render: \(url.path): \(error)\n".utf8))
            failures += 1
        }
    }

    /// Hosts the view in an offscreen window and snapshots it. Real AppKit-backed controls draw (switches);
    /// only glass materials are missing.
    private static func snapshot(_ view: some View, _ scheme: ColorScheme) async -> NSBitmapImageRep? {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, scheme))
        host.appearance = appearance
        let size = host.fittingSize
        guard size.width > 0, size.height > 0 else { return nil }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // Lets onAppear and animations settle before the snapshot.
        try? await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        window.contentView = nil
        return rep
    }
}

/// A stretch of desktop under the menu bar, so the indicator is judged where it really appears.
private struct HUDBackdrop<Content: View>: View {
    @ViewBuilder let content: Content
    @SwiftUI.Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: HUDPlacement.gap) {
            Rectangle().fill(.bar).frame(height: 24)
            content
            Spacer(minLength: 0)
        }
        .frame(width: HUD.size.width + 60, height: 24 + HUDPlacement.gap + HUD.size.height + 30)
        .background(LinearGradient(colors: scheme == .dark
                                   ? [Color(red: 0.10, green: 0.12, blue: 0.22), Color(red: 0.20, green: 0.14, blue: 0.30)]
                                   : [Color(red: 0.55, green: 0.70, blue: 0.92), Color(red: 0.80, green: 0.72, blue: 0.88)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// The three menu bar glyphs side by side, as they'd sit in a 24 pt bar.
private struct MenuBarStrip: View {
    var body: some View {
        HStack(spacing: 18) {
            ForEach([Zone.dim, .native, .boost], id: \.self) { Image(systemName: BrightnessBar.symbol(for: $0)) }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 12)
        .frame(height: 24)
    }
}
