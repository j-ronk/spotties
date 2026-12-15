import Foundation

public protocol BacklightDevice: AnyObject {
    func read() -> Double?
    func write(_ value: Double) -> Bool
}

public protocol Dimmer: AnyObject {
    func apply(factor: Double)
    func reset()
}

/// Main actor: the real one owns an AppKit window.
@MainActor
public protocol Booster: AnyObject {
    func apply(factor: Double)
    func stop()
}

/// Runs a per-frame callback with the seconds since start until it returns false or `stop` is called.
/// Starting again replaces the running callback.
@MainActor
public protocol FrameDriver: AnyObject {
    func start(_ tick: @escaping (TimeInterval) -> Bool)
    func stop()
}

@MainActor
public protocol Environment: AnyObject {
    /// Potential EDR headroom (max colour component value the panel can reach); 1.0 means no EDR.
    var headroom: Double { get }
    var onBattery: Bool { get }
}

public struct SpottiesSettings: Equatable, Codable {
    public var boostAllowed = true
    public var boostOnBattery = true
    public var extraDarkAllowed = true

    public init() {}

    /// Keys missing from older saves (0.1.0 had no extraDarkAllowed) keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SpottiesSettings()
        boostAllowed = try c.decodeIfPresent(Bool.self, forKey: .boostAllowed) ?? d.boostAllowed
        boostOnBattery = try c.decodeIfPresent(Bool.self, forKey: .boostOnBattery) ?? d.boostOnBattery
        extraDarkAllowed = try c.decodeIfPresent(Bool.self, forKey: .extraDarkAllowed) ?? d.extraDarkAllowed
    }
}
