import Foundation
@testable import SpottiesKit

final class FakeBacklight: BacklightDevice {
    var value: Double
    var available = true
    var writes: [Double] = []
    init(_ value: Double) { self.value = value }
    func read() -> Double? { available ? value : nil }
    func write(_ v: Double) -> Bool {
        writes.append(v)
        value = v
        return true
    }
}

final class FakeDimmer: Dimmer {
    var factor: Double?
    var resets = 0
    func apply(factor: Double) { self.factor = factor }
    func reset() { factor = nil; resets += 1 }
}

final class FakeBooster: Booster {
    var factor: Double?
    var stops = 0
    func apply(factor: Double) { self.factor = factor }
    func stop() { factor = nil; stops += 1 }
}

final class FakeEnvironment: Environment {
    var headroom = 2.0
    var onBattery = false
}

/// Frames only advance when the test says so.
@MainActor
final class ManualFrameDriver: FrameDriver {
    var tick: ((TimeInterval) -> Bool)?
    var starts = 0
    var running: Bool { tick != nil }
    func start(_ tick: @escaping (TimeInterval) -> Bool) { starts += 1; self.tick = tick }
    func stop() { tick = nil }
    func advance(to elapsed: TimeInterval) {
        guard let tick else { return }
        if !tick(elapsed) { self.tick = nil }
    }
}
