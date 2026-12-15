import Foundation

@MainActor
public final class BrightnessController {
    public let config: CurveConfig
    public let mapping: BacklightMapping
    private let backlight: BacklightDevice
    private let dimmer: Dimmer
    private let booster: Booster
    private let environment: Environment
    private let frameDriver: FrameDriver?

    public private(set) var step: Int
    public private(set) var output: Output
    public var settings: SpottiesSettings {
        didSet {
            // Out of the dim range for good: turning extra dark back on leaves the step where it is.
            step = max(step, lowestStep)
            userReapply()
        }
    }
    public var onChange: ((BrightnessController) -> Void)?

    /// What we believe the backlight holds; anything else read back was set by someone else.
    private var lastWritten: Double?
    private var dimActive = false
    private var boostActive = false
    /// A changed reading seen once; it only counts as someone else's once the next tick reads it again.
    private var pendingExternal: Double?
    /// Following macOS: hands off the backlight until our own keys or settings are used again.
    private var following = false
    /// Luminance currently on screen; glides start here, so a key mid-glide retargets without a jump.
    private var shownNits: Double
    private var glideTarget: Double?
    private var currentTarget: Double

    /// Readback tolerance: DisplayServices stores a Float, and anything finer than this isn't a user's change.
    private static let externalChangeThreshold = 0.01
    private static let sameValue = 0.0005

    public init(config: CurveConfig, mapping: BacklightMapping, backlight: BacklightDevice, dimmer: Dimmer,
                booster: Booster, environment: Environment, settings: SpottiesSettings,
                frameDriver: FrameDriver? = nil) {
        self.config = config
        self.mapping = mapping
        self.backlight = backlight
        self.dimmer = dimmer
        self.booster = booster
        self.environment = environment
        self.frameDriver = frameDriver
        self.settings = settings
        let current = backlight.read()
        lastWritten = current
        let b = current ?? mapping.backlight(forNits: mapping.maxNits)
        shownNits = mapping.nits(forBacklight: b)
        currentTarget = shownNits
        step = 0
        output = Output(backlight: b, dimFactor: 1, boostFactor: 1, zone: .native)
        step = max(Curve.nearestStep(forLevel: Curve.level(forNits: shownNits, config), config), lowestStep)
    }

    public var boostAvailable: Bool {
        settings.boostAllowed && (!environment.onBattery || settings.boostOnBattery)
    }

    public var ceilingNits: Double {
        guard boostAvailable else { return config.sdrMaxNits }
        return min(config.maxBoostNits, config.sdrMaxNits * max(environment.headroom, 1))
    }

    public var reachableSteps: Int {
        // Strictly below: a step sitting exactly on the ceiling looks the same as the one-past press that lands on it.
        let ceiling = ceilingNits * (1 - 1e-9)
        return (0..<config.steps).filter { nits(forStep: $0) < ceiling }.count
    }

    /// The bottom's counterpart to reachableSteps: without extra dark, stock's lowest step is as low as it goes.
    public var lowestStep: Int {
        settings.extraDarkAllowed ? 0 : config.stockMinStep
    }

    public var level: Double { Curve.level(forStep: step, config) }

    public func nits(forStep s: Int) -> Double { Curve.nits(forLevel: Curve.level(forStep: s, config), config) }

    /// One step past the last reachable one lands exactly on the ceiling; further presses would change nothing visible.
    public func stepUp() {
        guard step < config.steps - 1, step < reachableSteps else { return }
        step += 1
        userReapply()
    }

    /// From a clamped step, drop to the highest reachable one so the first press is always visible.
    public func stepDown() {
        guard step > lowestStep else { return }
        step = max(min(step - 1, reachableSteps - 1), lowestStep)
        userReapply()
    }

    public func setLevel(_ level: Double) {
        step = max(Curve.nearestStep(forLevel: level, config), lowestStep)
        userReapply()
    }

    /// Our own keys and settings are the user's latest word, so they override a reading still on hold.
    private func userReapply() {
        pendingExternal = nil
        following = false
        reapply()
    }

    /// Environment reapplies (headroom, power, wake) arrive right after a slider move too, since a lower backlight
    /// raises headroom; while a changed reading is on hold they leave the backlight alone for the next tick to judge.
    /// Every change glides (BrightIntosh's 0.2 s smoothstep) in log-luminance, through all three layers at once, so
    /// crossing into dim or boost is continuous.
    public func reapply() {
        // While following macOS nothing of ours is on screen, and writing the step's value would fight its fade.
        guard !following else {
            onChange?(self)
            return
        }
        let target = min(nits(forStep: step), ceilingNits)
        let out = Zones.output(forNits: target, ceilingNits: ceilingNits, mapping: mapping)
        if out.zone != output.zone {
            Log.brightness.notice("zone \(String(describing: self.output.zone), privacy: .public) -> \(String(describing: out.zone), privacy: .public), step \(self.step), \(target, format: .fixed(precision: 1)) nits, ceiling \(self.ceilingNits, format: .fixed(precision: 1))")
        }
        output = out
        currentTarget = target
        defer { onChange?(self) }

        // Already heading there: the running glide re-sends every layer each frame.
        if let glideTarget, abs(glideTarget - target) < 1e-9 { return }
        guard let frameDriver, abs(log(target / shownNits)) > 1e-6 else {
            frameDriver?.stop()
            glideTarget = nil
            applyFrame(nits: target)
            return
        }
        let from = log(shownNits), to = log(target)
        glideTarget = target
        frameDriver.start { [weak self] elapsed in
            guard let self else { return false }
            let p = Glide.eased(elapsed / Glide.duration)
            // Frozen while a backlight reading is on hold; the next sync either follows it or applies the target.
            let held = self.pendingExternal != nil
            guard p < 1 else {
                self.glideTarget = nil
                // Exact target: exp(log(x)) can land an ulp across the 500-nit or dim boundary.
                if !held { self.applyFrame(nits: target) }
                return false
            }
            if !held { self.applyFrame(nits: exp(from + (to - from) * p)) }
            return true
        }
    }

    /// Layers are always re-sent: after wake or a display change the system has dropped them.
    private func applyFrame(nits n: Double) {
        let f = Zones.output(forNits: n, ceilingNits: .greatestFiniteMagnitude, mapping: mapping)
        if f.zone != .boost && boostActive {
            booster.stop()
            boostActive = false
        }
        if f.zone != .dim && dimActive {
            dimmer.reset()
            dimActive = false
        }
        if pendingExternal == nil { writeBacklight(f.backlight) }
        if f.zone == .dim {
            dimmer.apply(factor: f.dimFactor)
            dimActive = true
        }
        if f.zone == .boost {
            booster.apply(factor: f.boostFactor)
            boostActive = true
        }
        shownNits = n
    }

    /// macOS wins: if something else moved the backlight, drop our layers and follow it without ever writing back.
    /// A changed reading is held for one tick and only followed once the next tick reads the same value: macOS
    /// animates its own changes, and EDR transitions can blip the value.
    public func syncFromSystem() {
        guard let current = backlight.read() else { return }
        if let last = lastWritten, abs(current - last) <= Self.externalChangeThreshold {
            if let pending = pendingExternal {
                Log.brightness.notice("backlight blip ignored: read \(pending, format: .fixed(precision: 4)), back to \(current, format: .fixed(precision: 4))")
                pendingExternal = nil
                // A glide that ran out while frozen never reached its target.
                if !following, glideTarget == nil, abs(log(currentTarget / shownNits)) > 1e-9 {
                    applyFrame(nits: currentTarget)
                }
            }
            return
        }
        guard let pending = pendingExternal, abs(current - pending) <= Self.externalChangeThreshold else {
            Log.brightness.notice("backlight read \(current, format: .fixed(precision: 4)) (expected \(self.lastWritten ?? -1, format: .fixed(precision: 4))) in \(String(describing: self.output.zone), privacy: .public): holding one tick")
            pendingExternal = current
            return
        }
        Log.brightness.notice("external backlight change \(self.lastWritten ?? -1, format: .fixed(precision: 4)) -> \(current, format: .fixed(precision: 4)) in \(String(describing: self.output.zone), privacy: .public): dropping layers and following")
        pendingExternal = nil
        following = true
        stopGlide()
        dropLayers()
        lastWritten = current
        shownNits = mapping.nits(forBacklight: current)
        currentTarget = shownNits
        step = max(Curve.nearestStep(forLevel: Curve.level(forNits: shownNits, config), config), lowestStep)
        output = Output(backlight: current, dimFactor: 1, boostFactor: 1, zone: .native)
        onChange?(self)
    }

    public func restoreStock() {
        stopGlide()
        dropLayers()
    }

    private func stopGlide() {
        frameDriver?.stop()
        glideTarget = nil
    }

    private func dropLayers() {
        if dimActive { dimmer.reset() }
        if boostActive { booster.stop() }
        dimActive = false
        boostActive = false
    }

    private func writeBacklight(_ value: Double) {
        if let current = backlight.read(), abs(current - value) < Self.sameValue {
            lastWritten = current
            return
        }
        if backlight.write(value) { lastWritten = value }
    }
}
