import CoreGraphics
import Foundation

public enum Builtin {
    public static var displayID: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}

/// Native backlight through DisplayServices' private symbols. There is no public API for the built-in backlight,
/// so everything is resolved at runtime and a missing symbol means "unavailable", never a crash.
public final class DisplayServicesBacklight: BacklightDevice {
    private typealias GetFloat = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFloat = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetBool = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32

    private static let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"

    public let displayID: CGDirectDisplayID
    private let get: GetFloat
    private let set: SetFloat
    private let ambient: GetBool?

    public init?(displayID: CGDirectDisplayID? = Builtin.displayID) {
        guard let displayID,
              let handle = dlopen(Self.path, RTLD_LAZY),
              let getSym = dlsym(handle, "DisplayServicesGetBrightness"),
              let setSym = dlsym(handle, "DisplayServicesSetBrightness")
        else { return nil }
        self.displayID = displayID
        get = unsafeBitCast(getSym, to: GetFloat.self)
        set = unsafeBitCast(setSym, to: SetFloat.self)
        ambient = dlsym(handle, "DisplayServicesAmbientLightCompensationEnabled").map { unsafeBitCast($0, to: GetBool.self) }
    }

    public func read() -> Double? {
        var value: Float = -1
        guard get(displayID, &value) == 0, (0...1).contains(value) else { return nil }
        return Double(value)
    }

    public func write(_ value: Double) -> Bool {
        set(displayID, Float(min(max(value, 0), 1))) == 0
    }

    /// "Automatically adjust brightness"; nil when macOS won't say.
    public var autoBrightnessEnabled: Bool? {
        guard let ambient else { return nil }
        var on = false
        return ambient(displayID, &on) == 0 ? on : nil
    }
}
