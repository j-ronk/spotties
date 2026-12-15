import Foundation

/// BrightIntosh's boost formula (GammaTechnique.gammaFactor, GPL-3.0, see THIRD_PARTY_NOTICES.md): the gamma
/// bonus is full while live EDR is at or below the panel's reference value and shrinks to nothing at 16.
public enum BoostGamma {
    /// MacBook Pro 14"/16" XDR values from BrightIntosh's getScreenRefGamma.
    public static let referenceEdr = 3.2
    public static let maxBonus = 0.59
    public static let maximumEdr = 16.0

    public static func factor(fraction: Double, currentEdr: Double) -> Double {
        let u = min(max(fraction, 0), 1)
        let clamped = min(max(currentEdr, referenceEdr), maximumEdr)
        let full = 1 + maxBonus * (1 - (clamped - referenceEdr) / (maximumEdr - referenceEdr))
        return 1 + (full - 1) * u
    }

    /// Spotties's boost factor (nits over SDR white) as BrightIntosh's 0...1 brightness setting.
    public static func fraction(boost: Double, maxBoost: Double) -> Double {
        guard maxBoost > 1 else { return 0 }
        return min(max((boost - 1) / (maxBoost - 1), 0), 1)
    }
}

/// BrightIntosh's fade: smoothstep, 0.2 s.
public enum Glide {
    public static let duration = 0.2
    public static func eased(_ progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Port of BrightIntosh's HDR engagement and recovery state machine (GammaTechnique.updateHDRAvailability and
/// helpers). Pure: the booster feeds it live EDR and acts on the decision.
public struct HDRLifecycle {
    public enum Availability: Equatable {
        case ready(newlyEngaged: Bool)
        /// restore: put the neutral table back; otherwise leave whatever is applied alone.
        case unavailable(restore: Bool)
    }

    public enum State: Equatable {
        case waitingForDisplayWake
        case confirmingLoss(until: Date, retainingGamma: Bool)
        case waitingForHDR(until: Date)
        case retainingTrigger(until: Date)
        case monitoringUnavailable
    }

    public struct Decision: Equatable {
        public var availability: Availability
        public var openTrigger = false
        public var closeTrigger = false
        public var recreateTrigger = false
    }

    public static let readyThreshold = 1.05
    public static let lossConfirmation: TimeInterval = 1.5
    public static let transientLossGrace: TimeInterval = 5
    public static let recoveryStabilization: TimeInterval = 2
    public static let engagementTimeout: TimeInterval = 10
    public static let triggerRetention: TimeInterval = 30

    public private(set) var state: State?
    public private(set) var isReady = false
    private var readySince: Date?
    private var recreatedDuringOutage = false

    public init() {}

    public var pollInterval: TimeInterval {
        if readySince != nil { return 0.25 }
        switch state {
        case .confirmingLoss, .waitingForHDR, .retainingTrigger: return 0.25
        case .waitingForDisplayWake, .monitoringUnavailable, nil: return 2
        }
    }

    /// Call right after the trigger window is (re)created.
    public mutating func beginEngagement(edr: Double, now: Date) -> Availability {
        state = .waitingForHDR(until: now.addingTimeInterval(Self.engagementTimeout))
        guard edr > Self.readyThreshold else {
            isReady = false
            readySince = nil
            return .unavailable(restore: false)
        }
        if recreatedDuringOutage {
            isReady = false
            readySince = now
            return .unavailable(restore: false)
        }
        reset(ready: true)
        return .ready(newlyEngaged: true)
    }

    public mutating func evaluate(edr: Double, asleep: Bool, triggerRendering: Bool, boostApplied: Bool,
                                  now: Date) -> Decision {
        let hdrReady = edr > Self.readyThreshold
        if asleep {
            if state != .waitingForDisplayWake { reset(to: .waitingForDisplayWake) }
            return Decision(availability: .unavailable(restore: true), closeTrigger: true)
        }
        if state == .waitingForDisplayWake {
            reset()
            return Decision(availability: .unavailable(restore: false), openTrigger: true)
        }

        if let current = state {
            if hdrReady { return Decision(availability: stabilized(now: now)) }
            readySince = nil
            if case let .confirmingLoss(until, true) = current {
                if now < until, triggerRendering {
                    // Hold the last applied gamma while macOS settles a brief headroom transition.
                    return Decision(availability: .unavailable(restore: false))
                }
                if now < until {
                    state = .confirmingLoss(until: min(until, now.addingTimeInterval(Self.lossConfirmation)),
                                            retainingGamma: false)
                    return Decision(availability: .unavailable(restore: true))
                }
            }
            switch current {
            case .waitingForDisplayWake, .monitoringUnavailable:
                break
            case let .confirmingLoss(until, _):
                if now >= until { beginRecovery(now: now) }
            case let .retainingTrigger(until):
                if now >= until {
                    recreatedDuringOutage = true
                    state = nil
                    return Decision(availability: .unavailable(restore: true), recreateTrigger: true)
                }
            case let .waitingForHDR(until):
                if now >= until {
                    if recreatedDuringOutage { state = .monitoringUnavailable } else { beginRecovery(now: now) }
                }
            }
            return Decision(availability: .unavailable(restore: true))
        }

        guard hdrReady else {
            let retaining = isReady && boostApplied && triggerRendering
            reset(to: .confirmingLoss(
                until: now.addingTimeInterval(retaining ? Self.transientLossGrace : Self.lossConfirmation),
                retainingGamma: retaining))
            return Decision(availability: .unavailable(restore: !retaining))
        }
        let becameReady = !isReady
        isReady = true
        return Decision(availability: .ready(newlyEngaged: becameReady))
    }

    private mutating func stabilized(now: Date) -> Availability {
        guard let since = readySince else {
            readySince = now
            return .unavailable(restore: false)
        }
        guard now.timeIntervalSince(since) >= Self.recoveryStabilization else { return .unavailable(restore: false) }
        reset(ready: true)
        return .ready(newlyEngaged: true)
    }

    private mutating func beginRecovery(now: Date) {
        isReady = false
        readySince = nil
        if recreatedDuringOutage {
            state = .monitoringUnavailable
            return
        }
        state = .retainingTrigger(until: now.addingTimeInterval(Self.triggerRetention))
    }

    private mutating func reset(to newState: State? = nil, ready: Bool = false) {
        state = newState
        isReady = ready
        readySince = nil
        recreatedDuringOutage = false
    }
}
