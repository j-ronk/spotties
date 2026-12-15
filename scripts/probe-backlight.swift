// Read-only: prints the built-in display ID and the current backlight. Never writes.
// Usage: swift scripts/probe-backlight.swift
import CoreGraphics
import Foundation

var ids = [CGDirectDisplayID](repeating: 0, count: 16)
var count: UInt32 = 0
CGGetOnlineDisplayList(16, &ids, &count)
guard let id = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) else {
    print("no built-in display online (lid closed?)")
    exit(1)
}
print("built-in display", id)

let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
typealias GetFloat = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
typealias GetBool = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
for name in ["DisplayServicesGetBrightness", "DisplayServicesGetLinearBrightness"] {
    guard let sym = handle.flatMap({ dlsym($0, name) }) else { print(name, "missing"); continue }
    var v: Float = -1
    let r = unsafeBitCast(sym, to: GetFloat.self)(id, &v)
    print(name, r == 0 ? String(v) : "error \(r)")
}
if let sym = handle.flatMap({ dlsym($0, "DisplayServicesAmbientLightCompensationEnabled") }) {
    var on = false
    let r = unsafeBitCast(sym, to: GetBool.self)(id, &on)
    print("auto-brightness", r == 0 ? String(on) : "error \(r)")
}
