import AppKit
import IOKit.ps

extension Builtin {
    @MainActor
    public static var screen: NSScreen? {
        guard let id = displayID else { return nil }
        return NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
    }
}

@MainActor
public final class SystemEnvironment: Environment {
    private let screen: () -> NSScreen?
    private var powerSource: CFRunLoopSource?
    private var observer: NSObjectProtocol?
    public var onChange: (() -> Void)?

    public init(screen: @escaping () -> NSScreen?) {
        self.screen = screen
    }

    /// Potential, not live: live headroom ramps for a second each time EDR engages, and a ceiling that followed
    /// it would rewrite the boost every frame of the ramp. The booster reads live EDR itself.
    public var headroom: Double {
        max(screen()?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1, 1)
    }

    public var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPMBatteryPowerKey
    }

    public func startObserving() {
        guard powerSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let env = Unmanaged<SystemEnvironment>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { env.onChange?() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
    }

    public func stopObserving() {
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        powerSource = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }
}
