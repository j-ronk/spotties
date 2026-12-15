import CoreGraphics
import Foundation

public enum GammaTable {
    /// Never scale to pure black: a zero table on a dim backlight reads as a dead screen.
    public static let minimumFactor = 0.02

    public static func scaled(_ table: [CGGammaValue], by factor: Double) -> [CGGammaValue] {
        let f = CGGammaValue(min(max(factor, minimumFactor), 1))
        return table.map { min(max($0 * f, 0), 1) }
    }

    /// Above 1 on purpose: with the panel in EDR mode, entries past 1.0 land in the extended range.
    public static func lifted(_ table: [CGGammaValue], by factor: Double) -> [CGGammaValue] {
        let f = CGGammaValue(max(factor, 1))
        return table.map { max($0 * f, 0) }
    }

    /// Below this every channel's top entry is a macOS fade (sleep, lock, reconfigure), not a usable baseline.
    public static let fadedOutEndpoint: CGGammaValue = 0.25

    public static func baseline(red: [CGGammaValue], green: [CGGammaValue], blue: [CGGammaValue])
        -> (red: [CGGammaValue], green: [CGGammaValue], blue: [CGGammaValue]) {
        let top = max(red.last ?? 0, green.last ?? 0, blue.last ?? 0)
        guard red.count > 1, top >= fadedOutEndpoint else {
            let ramp = identity(count: 256)
            return (ramp, ramp, ramp)
        }
        return (red, green, blue)
    }

    /// BrightIntosh's GammaTable.reapplyIfLastValuesDrifted test: another process or macOS rewrote the table if
    /// any channel's top entry is off from what we wrote by more than `tolerance`.
    public static let driftTolerance: CGGammaValue = 0.003

    public static func drifted(expected: [CGGammaValue], current: [CGGammaValue]) -> Bool {
        guard let e = expected.last, let c = current.last else { return false }
        return abs(e - c) > driftTolerance
    }

    public static func identity(count: Int) -> [CGGammaValue] {
        guard count > 1 else { return [1] }
        return (0..<count).map { CGGammaValue($0) / CGGammaValue(count - 1) }
    }
}

/// The one writer of the built-in display's gamma table: dimming scales it below 1, boost lifts it above 1.
/// macOS drops custom gamma when the process exits, which is what keeps a crash from leaving the screen dim
/// or boosted.
public final class DisplayGamma: Dimmer {
    /// BrightIntosh reads and writes 256-entry tables.
    static let tableSize = 256

    private let displayID: CGDirectDisplayID
    private var red: [CGGammaValue] = []
    private var green: [CGGammaValue] = []
    private var blue: [CGGammaValue] = []
    private var active = false
    private var written: (r: [CGGammaValue], g: [CGGammaValue], b: [CGGammaValue])?

    public init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
        captureOriginal()
    }

    public func apply(factor: Double) {
        guard factor < 1 else { reset(); return }
        write(GammaTable.scaled(red, by: factor), GammaTable.scaled(green, by: factor), GammaTable.scaled(blue, by: factor))
    }

    public func lift(by factor: Double) {
        guard factor > 1 else { reset(); return }
        write(GammaTable.lifted(red, by: factor), GammaTable.lifted(green, by: factor), GammaTable.lifted(blue, by: factor))
    }

    /// Re-sends the last table if something else has replaced it. Returns true when it had to.
    @discardableResult
    public func repairIfDrifted() -> Bool {
        guard active, let written, let current = readTable() else { return false }
        guard GammaTable.drifted(expected: written.r, current: current.r)
            || GammaTable.drifted(expected: written.g, current: current.g)
            || GammaTable.drifted(expected: written.b, current: current.b) else { return false }
        Log.brightness.notice("gamma drifted (top red \(current.r.last ?? -1, format: .fixed(precision: 4)), wrote \(written.r.last ?? -1, format: .fixed(precision: 4))): re-sent")
        write(written.r, written.g, written.b)
        return true
    }

    public func reset() {
        guard active else { return }
        CGDisplayRestoreColorSyncSettings()
        active = false
        written = nil
        // A profile change while we held the table would otherwise be lost the next time we write it.
        captureOriginal()
    }

    private func write(_ r: [CGGammaValue], _ g: [CGGammaValue], _ b: [CGGammaValue]) {
        let result = CGSetDisplayTransferByTable(displayID, UInt32(r.count), r, g, b)
        if result == .success {
            active = true
            written = (r, g, b)
        } else {
            Log.brightness.error("gamma write failed: \(result.rawValue)")
        }
    }

    private func readTable() -> (r: [CGGammaValue], g: [CGGammaValue], b: [CGGammaValue])? {
        var r = [CGGammaValue](repeating: 0, count: Self.tableSize)
        var g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(displayID, UInt32(Self.tableSize), &r, &g, &b, &count) == .success,
              count > 1 else { return nil }
        let n = Int(count)
        return (Array(r.prefix(n)), Array(g.prefix(n)), Array(b.prefix(n)))
    }

    private func captureOriginal() {
        let t = readTable() ?? ([], [], [])
        let table = GammaTable.baseline(red: t.r, green: t.g, blue: t.b)
        red = table.red
        green = table.green
        blue = table.blue
    }
}
