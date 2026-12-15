import Foundation
import QuartzCore

/// Drives glides from a main-run-loop timer at about 120 Hz, in common modes so menus and drags don't stall it.
@MainActor
public final class TimerFrameDriver: FrameDriver {
    private var timer: Timer?

    public init() {}

    public func start(_ tick: @escaping (TimeInterval) -> Bool) {
        stop()
        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if !tick(CACurrentMediaTime() - began) { self?.stop() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }
}
