import AppKit
import ApplicationServices
import Combine
import SpottiesKit
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var step = 0
    @Published private(set) var reachable = 29
    @Published private(set) var lowest = 0
    @Published private(set) var zone: Zone = .native
    @Published private(set) var zones: [Zone] = []
    @Published private(set) var warnings: [String] = []
    @Published private(set) var settings: SpottiesSettings
    @Published private(set) var openAtLogin = SMAppService.mainApp.status == .enabled

    let steps: Int
    private let store = SettingsStore()
    private let backlight: DisplayServicesBacklight?
    private let environment: SystemEnvironment
    private let controller: BrightnessController?
    private let hud = HUD()
    private var tap: BrightnessKeyTap?
    private var tapStatus: TapStatus = .denied
    private var timer: Timer?
    private var lastHeadroom = 1.0
    private var ticks = 0
    /// macOS can settle the backlight a moment after wake; reading it then would look like the user moved it.
    private var syncPausedUntil = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    var available: Bool { controller != nil }
    var menuBarSymbol: String { BrightnessBar.symbol(for: zone) }

    init() {
        let config = CurveConfig()
        steps = config.steps
        let loaded = store.load()
        settings = loaded
        backlight = DisplayServicesBacklight()
        // One owner of the gamma table: dimming and boost never fight over it.
        let gamma = backlight.map { DisplayGamma(displayID: $0.displayID) }
        let booster = EDRBooster(screen: { Builtin.screen }, gamma: gamma,
                                 maxBoost: config.maxBoostNits / config.sdrMaxNits)
        environment = SystemEnvironment(screen: { Builtin.screen })
        if let backlight, let gamma {
            controller = BrightnessController(
                config: config, mapping: PowerCurveMapping(), backlight: backlight,
                dimmer: gamma, booster: booster,
                environment: environment, settings: loaded, frameDriver: TimerFrameDriver())
        } else {
            controller = nil
        }
    }

    func start() {
        guard let controller else { refreshWarnings(); return }
        controller.onChange = { [weak self] c in self?.publish(c) }
        publish(controller)
        lastHeadroom = environment.headroom

        let tap = BrightnessKeyTap { [weak self] key in
            MainActor.assumeIsolated { self?.handle(key) }
        }
        self.tap = tap
        // Once per launch; the 1 s tick starts the tap as soon as access is granted, no relaunch needed.
        BrightnessKeyTap.requestAccessIfNeeded()
        tapStatus = tap.start()

        environment.onChange = { [weak self] in self?.controller?.reapply() }
        environment.startObserving()
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didWake() }
            })
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshWarnings() }
            })
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refreshWarnings()
    }

    func stop() {
        timer?.invalidate()
        tap?.stop()
        environment.stopObserving()
        controller?.restoreStock()
    }

    func setStep(_ value: Double) {
        guard let controller else { return }
        controller.setLevel(Double(value) / Double(steps - 1))
    }

    func setExtraDarkAllowed(_ on: Bool) { updateSettings { $0.extraDarkAllowed = on } }
    func setBoostAllowed(_ on: Bool) { updateSettings { $0.boostAllowed = on } }
    func setBoostOnBattery(_ on: Bool) { updateSettings { $0.boostOnBattery = on } }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Spotties: open at login failed: \(error.localizedDescription)")
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openAccessibilitySettings() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func updateSettings(_ change: (inout SpottiesSettings) -> Void) {
        change(&settings)
        store.save(settings)
        controller?.settings = settings
    }

    private func handle(_ key: BrightnessKey) {
        guard let controller else { return }
        switch key {
        case .up: controller.stepUp()
        case .down: controller.stepDown()
        }
        hud.show(controller, on: Builtin.screen)
    }

    private func publish(_ c: BrightnessController) {
        if step != c.step { step = c.step }
        if reachable != c.reachableSteps { reachable = c.reachableSteps }
        if lowest != c.lowestStep { lowest = c.lowestStep }
        if zone != c.output.zone { zone = c.output.zone }
        let z = c.barZones
        if zones != z { zones = z }
        hud.refresh(c)
    }

    private func didWake() {
        syncPausedUntil = Date().addingTimeInterval(3)
        controller?.reapply()
        for delay in [1.0, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.controller?.reapply() }
        }
    }

    private func tick() {
        guard let controller else { return }
        if Date() >= syncPausedUntil { controller.syncFromSystem() }
        // Heat and power changes move EDR headroom without a notification.
        let headroom = environment.headroom
        if abs(headroom - lastHeadroom) > 0.02 {
            Log.brightness.notice("headroom \(self.lastHeadroom, format: .fixed(precision: 3)) -> \(headroom, format: .fixed(precision: 3))")
            lastHeadroom = headroom
            controller.reapply()
        }
        // Accessibility can be granted or revoked while we run; an untrusted tap silently stops seeing keys.
        if let tap {
            let trusted = AXIsProcessTrusted()
            if tapStatus == .running && !trusted {
                tap.stop()
                tapStatus = .denied
                refreshWarnings()
            } else if tapStatus != .running && trusted {
                tapStatus = tap.start()
                refreshWarnings()
            }
        }
        // App launches and quits arrive by notification; only auto-brightness needs polling, and rarely.
        ticks += 1
        if ticks % 10 == 0 { refreshWarnings() }
    }

    private func refreshWarnings() {
        let ids = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let w = Warnings.current(autoBrightnessOn: backlight?.autoBrightnessEnabled, runningBundleIDs: ids,
                                 tap: available ? tapStatus : .running, backlightAvailable: available)
        if w != warnings { warnings = w }
    }
}
