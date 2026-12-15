import AppKit
import ApplicationServices
import CoreGraphics

public enum BrightnessKey: Equatable { case up, down }

public enum TapStatus: Equatable { case running, denied, failed }

/// One physical press can arrive both as an NX system-defined event and as a key-down (keycode 144/145).
/// MonitorControl acts on both; this keeps that, but a second source within a few ms is the same press.
public struct KeyDeduper {
    public enum Source: Equatable { case systemDefined, keyCode }
    static let window: TimeInterval = 0.03
    private var last: (key: BrightnessKey, source: Source, at: TimeInterval)?

    public init() {}

    public mutating func shouldAct(_ key: BrightnessKey, source: Source, at time: TimeInterval) -> Bool {
        if let last, last.key == key, last.source != source, time - last.at < Self.window { return false }
        last = (key, source, time)
        return true
    }
}

/// Catches the built-in brightness keys and swallows them so macOS neither moves the backlight nor shows its HUD.
/// Same tap as MonitorControl's MediaKeyTap (MIT, see THIRD_PARTY_NOTICES.md): session tap, head insert, default
/// (filtering) tap on NX key-down and NX system-defined; brightness arrives as system-defined subtype 8 keys 2/3
/// and as key-downs with keycodes 144/145. Auto-repeat comes as repeated events and steps each time.
public final class BrightnessKeyTap {
    private static let systemDefined = CGEventType(rawValue: 14)!
    private static let auxKeySubtype: Int16 = 8
    private static let brightnessUp = 2
    private static let brightnessDown = 3
    private static let keyDownState = 0xA
    private static let brightnessUpKeyCode: Int64 = 144
    private static let brightnessDownKeyCode: Int64 = 145

    private let isTrusted: () -> Bool
    private let handler: (BrightnessKey) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var deduper = KeyDeduper()

    public var isInstalled: Bool { tap != nil }

    public init(isTrusted: @escaping () -> Bool = { AXIsProcessTrusted() }, handler: @escaping (BrightnessKey) -> Void) {
        self.isTrusted = isTrusted
        self.handler = handler
    }

    public static func decode(type: CGEventType, subtype: Int16, data1: Int) -> (key: BrightnessKey, isDown: Bool)? {
        guard type == systemDefined, subtype == auxKeySubtype else { return nil }
        let isDown = ((data1 & 0xFF00) >> 8) == keyDownState
        switch (data1 & 0xFFFF_0000) >> 16 {
        case brightnessUp: return (.up, isDown)
        case brightnessDown: return (.down, isDown)
        default: return nil
        }
    }

    public static func decodeKeyCode(_ keycode: Int64) -> BrightnessKey? {
        switch keycode {
        case brightnessUpKeyCode: return .up
        case brightnessDownKeyCode: return .down
        default: return nil
        }
    }

    /// The system prompt is what lists the app under Accessibility; without it the user has to add it with +.
    public static func requestAccessIfNeeded(isTrusted: () -> Bool = { AXIsProcessTrusted() },
                                             prompt: () -> Void = {
                                                 let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                                                 _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                                             }) {
        if !isTrusted() { prompt() }
    }

    public func start() -> TapStatus {
        if tap != nil { return .running }
        guard isTrusted() else { return .denied }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: (CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue))
                | (CGEventMask(1) << CGEventMask(Self.systemDefined.rawValue)),
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<BrightnessKeyTap>.fromOpaque(refcon).takeUnretainedValue()
                return tap.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else { return .failed }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        self.source = source
        return .running
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let now = ProcessInfo.processInfo.systemUptime
        if type == .keyDown {
            let keycode = event.getIntegerValueField(.keyboardEventKeycode)
            guard let key = Self.decodeKeyCode(keycode) else { return Unmanaged.passUnretained(event) }
            let repeating = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            act(key, source: .keyCode, repeating: repeating, at: now)
            return nil
        }
        guard type == Self.systemDefined, let ns = NSEvent(cgEvent: event),
              let decoded = Self.decode(type: type, subtype: ns.subtype.rawValue, data1: ns.data1)
        else { return Unmanaged.passUnretained(event) }
        if decoded.isDown { act(decoded.key, source: .systemDefined, repeating: ns.data1 & 1 == 1, at: now) }
        return nil
    }

    private func act(_ key: BrightnessKey, source: KeyDeduper.Source, repeating: Bool, at time: TimeInterval) {
        let acts = deduper.shouldAct(key, source: source, at: time)
        if !repeating {
            Log.brightness.notice("key \(String(describing: key), privacy: .public) via \(String(describing: source), privacy: .public)\(acts ? "" : " (same press, ignored)", privacy: .public)")
        }
        if acts { handler(key) }
    }
}
