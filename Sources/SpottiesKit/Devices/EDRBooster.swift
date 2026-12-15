import AppKit
import Metal
import MetalKit
import QuartzCore

/// XDR boost, ported from BrightIntosh's GammaTechnique (GPL-3.0, see THIRD_PARTY_NOTICES.md): a one-point EDR
/// window keeps the panel in EDR mode, and the shared gamma table is multiplied by BrightIntosh's factor once
/// HDRLifecycle says EDR is ready. Spotties only changes the boost fraction per step.
@MainActor
public final class EDRBooster: Booster {
    /// After leaving boost the trigger stays up this long, so stepping back up doesn't wait for EDR to engage again.
    static let linger: TimeInterval = 30
    static let upwardStabilization: TimeInterval = 1.5
    static let fadeFrame: TimeInterval = 0.016
    static let epsilon = 0.001

    private let screen: () -> NSScreen?
    private let gamma: DisplayGamma?
    private let maxBoost: Double
    private var trigger: HDRTriggerWindow?
    private var lifecycle = HDRLifecycle()
    private var fraction = 0.0
    private var applied = 1.0
    private var boosting = false
    private var fadeTimer: Timer?
    private var pollTimer: Timer?
    private var upward: DispatchWorkItem?
    private var lingerClose: DispatchWorkItem?
    private var lastDriftCheck = Date.distantPast

    public var hasWindow: Bool { trigger != nil }

    public init(screen: @escaping () -> NSScreen?, gamma: DisplayGamma?, maxBoost: Double = 2) {
        self.screen = screen
        self.gamma = gamma
        self.maxBoost = maxBoost
    }

    /// BrightIntosh's position: the top-left point, under the MacBook's rounded corner.
    public static func triggerFrame(in screenFrame: NSRect) -> NSRect {
        NSRect(x: screenFrame.minX, y: screenFrame.maxY - 1, width: 1, height: 1)
    }

    public func apply(factor: Double) {
        fraction = BoostGamma.fraction(boost: factor, maxBoost: maxBoost)
        boosting = true
        lingerClose?.cancel()
        lingerClose = nil
        guard let screen = screen() else { return }
        if trigger == nil {
            engage(on: screen, userChange: true)
        } else {
            evaluate(on: screen, userChange: true)
        }
        schedulePoll()
    }

    public func stop() {
        guard boosting || trigger != nil else { return }
        if boosting { Log.brightness.notice("boost stop") }
        boosting = false
        fraction = 0
        cancelFade()
        upward?.cancel()
        upward = nil
        pollTimer?.invalidate()
        pollTimer = nil
        // Only undo our own lift: the table may belong to dimming by now.
        if applied != 1 { setApplied(1) }
        guard trigger != nil, lingerClose == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lingerClose = nil
            guard !self.boosting else { return }
            self.closeTrigger()
            self.lifecycle = HDRLifecycle()
        }
        lingerClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger, execute: work)
    }

    // MARK: - Lifecycle

    private func live(_ screen: NSScreen) -> Double { screen.maximumExtendedDynamicRangeColorComponentValue }

    private var displayAsleep: Bool {
        guard let id = Builtin.displayID else { return false }
        return CGDisplayIsAsleep(id) != 0
    }

    private func engage(on screen: NSScreen, userChange: Bool) {
        openTrigger(on: screen)
        let availability = lifecycle.beginEngagement(edr: live(screen), now: Date())
        Log.brightness.notice("EDR trigger up: live \(self.live(screen), format: .fixed(precision: 3)), potential \(screen.maximumPotentialExtendedDynamicRangeColorComponentValue, format: .fixed(precision: 3))")
        handle(availability, on: screen, userChange: userChange)
    }

    private func evaluate(on screen: NSScreen, userChange: Bool) {
        let before = lifecycle.state
        let d = lifecycle.evaluate(edr: live(screen), asleep: displayAsleep, triggerRendering: trigger?.isRendering ?? false,
                                   boostApplied: applied > 1 + Self.epsilon, now: Date())
        if lifecycle.state != before {
            Log.brightness.notice("HDR \(String(describing: before), privacy: .public) -> \(String(describing: self.lifecycle.state), privacy: .public), live \(self.live(screen), format: .fixed(precision: 3))")
        }
        if d.closeTrigger { closeTrigger() }
        if d.recreateTrigger || d.openTrigger {
            closeTrigger()
            engage(on: screen, userChange: userChange)
            return
        }
        handle(d.availability, on: screen, userChange: userChange)
    }

    private func handle(_ availability: HDRLifecycle.Availability, on screen: NSScreen, userChange: Bool) {
        switch availability {
        case .unavailable(restore: true):
            cancelFade()
            upward?.cancel()
            upward = nil
            setApplied(1)
        case .unavailable(restore: false):
            if case .confirmingLoss(_, true) = lifecycle.state { cancelFade() }
        case let .ready(newlyEngaged):
            let target = BoostGamma.factor(fraction: fraction, currentEdr: live(screen))
            if newlyEngaged {
                Log.brightness.notice("HDR ready: live \(self.live(screen), format: .fixed(precision: 3)), gamma -> \(target, format: .fixed(precision: 3))")
                fade(to: target)
            } else if userChange {
                // The controller's glide is the fade for key presses.
                cancelFade()
                setApplied(target)
            } else if target > applied + Self.epsilon {
                deferUpward()
            } else if abs(target - applied) > Self.epsilon, fadeTimer == nil {
                fade(to: target)
            }
        }
    }

    /// EDR ramps send dozens of parameter changes; an upward change from them waits for EDR to settle.
    private func deferUpward() {
        guard upward == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.upward = nil
            guard self.boosting, let screen = self.screen(), self.lifecycle.isReady else { return }
            let target = BoostGamma.factor(fraction: self.fraction, currentEdr: self.live(screen))
            if abs(target - self.applied) > Self.epsilon { self.fade(to: target) }
        }
        upward = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.upwardStabilization, execute: work)
    }

    private func schedulePoll() {
        guard boosting, pollTimer == nil else { return }
        let timer = Timer(timeInterval: lifecycle.pollInterval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pollTimer = nil
                guard self.boosting, let screen = self.screen() else { return }
                self.evaluate(on: screen, userChange: false)
                self.repairDrift()
                self.schedulePoll()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    /// BrightIntosh checks every 2 s that nothing else has replaced the boosted table.
    private func repairDrift() {
        guard Date().timeIntervalSince(lastDriftCheck) >= 2 else { return }
        lastDriftCheck = Date()
        guard lifecycle.isReady, fadeTimer == nil, upward == nil, applied > 1 + Self.epsilon else { return }
        gamma?.repairIfDrifted()
    }

    // MARK: - Gamma

    private func setApplied(_ factor: Double) {
        if factor > 1 + Self.epsilon { gamma?.lift(by: factor) } else { gamma?.reset() }
        applied = factor
    }

    private func cancelFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
    }

    private func fade(to target: Double) {
        cancelFade()
        let start = applied
        guard abs(start - target) > Self.epsilon else {
            setApplied(target)
            return
        }
        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: Self.fadeFrame, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let p = (CACurrentMediaTime() - began) / Glide.duration
                self.setApplied(start + (target - start) * Glide.eased(p))
                if p >= 1 {
                    timer.invalidate()
                    self.fadeTimer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    // MARK: - Trigger

    private func openTrigger(on screen: NSScreen) {
        closeTrigger()
        let window = HDRTriggerWindow(screen: screen)
        window.open(at: Self.triggerFrame(in: screen.frame))
        trigger = window
    }

    private func closeTrigger() {
        guard let trigger else { return }
        trigger.orderOut(nil)
        trigger.close()
        self.trigger = nil
        Log.brightness.notice("EDR trigger closed")
    }
}

/// BrightIntosh's OverlayWindow in its trigger form: 1×1, borderless, above the shielding level, click-through.
@MainActor
final class HDRTriggerWindow: NSWindow, NSWindowDelegate {
    private var view: HDRTriggerView?
    private let target: NSScreen

    init(screen: NSScreen) {
        target = screen
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: [],
                   backing: NSWindow.BackingStoreType(rawValue: 0)!, defer: false)
        // Capturing some applications (like games) can reorder their windows at the shielding level.
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        canHide = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        alphaValue = 1
        collectionBehavior = [.stationary, .canJoinAllSpaces, .ignoresCycle, .canJoinAllApplications, .fullScreenAuxiliary]
        animationBehavior = .none
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        // Spotties's own rule: keep screenshots and screen sharing free of our windows.
        sharingType = .none
        delegate = self
    }

    var isRendering: Bool {
        guard isVisible, occlusionState.contains(.visible), let view, let last = view.lastFrameCompletion,
              view.lastError == nil else { return false }
        return Date().timeIntervalSince(last) <= 1
    }

    func open(at rect: NSRect) {
        setFrame(rect, display: true)
        let view = HDRTriggerView(frame: NSRect(origin: .zero, size: rect.size))
        view.autoresizingMask = [.width, .height]
        contentView = view
        self.view = view
        displayIfNeeded()
        orderFrontRegardless()
        view.draw()
    }

    func windowDidMove(_ notification: Notification) {
        let ideal = EDRBooster.triggerFrame(in: target.frame).origin
        if frame.origin != ideal { setFrameOrigin(ideal) }
    }
}

/// BrightIntosh's Overlay MTKView without the multiply option: a 1×1 drawable cleared to 1.6 in extended linear
/// sRGB, redrawn at 5 fps.
@MainActor
final class HDRTriggerView: MTKView, MTKViewDelegate {
    static let clearValue = 1.6
    private var commandQueue: MTLCommandQueue?
    private(set) var lastFrameCompletion: Date?
    private(set) var lastError: String?

    init(frame: CGRect) {
        super.init(frame: frame, device: MTLCreateSystemDefaultDevice())
        autoResizeDrawable = false
        drawableSize = CGSize(width: 1, height: 1)
        commandQueue = device?.makeCommandQueue()
        delegate = self
        colorPixelFormat = .rgba16Float
        colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        clearColor = MTLClearColorMake(Self.clearValue, Self.clearValue, Self.clearValue, 1)
        preferredFramesPerSecond = 5
        if let layer = layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = true
            layer.isOpaque = false
            layer.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            layer.pixelFormat = .rgba16Float
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { render() }
    }

    private func render() {
        guard let commandQueue, let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let buffer = commandQueue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.addCompletedHandler { [weak self] done in
            let ok = done.status == .completed
            let error = done.error?.localizedDescription
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if ok { self.lastFrameCompletion = Date(); self.lastError = nil } else { self.lastError = error ?? "failed" }
                }
            }
        }
        buffer.commit()
    }
}
