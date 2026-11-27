// Read-only probe for the Cintiq 27QHD Touch pen interface (USB 056A:032B).
// Prints decoded pen reports (position, pressure, tilt, buttons) for N seconds.
// Usage: probe [seconds] [--init]
//   --init  sends feature report 02 02 (switches the tablet into Wacom report mode,
//           same as OpenTabletDriver's FeatureInitReport "AgI=").
import Foundation
import IOKit.hid

let args = CommandLine.arguments
let seconds = Double(args.dropFirst().first(where: { Double($0) != nil }) ?? "20") ?? 20
let sendInit = args.contains("--init")

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey: 0x056A,
    kIOHIDProductIDKey: 0x032B,
] as CFDictionary)

var counts: [UInt8: Int] = [:]
var lastPrint = Date.distantPast
var maxPressure: UInt32 = 0
var buffers: [UnsafeMutablePointer<UInt8>] = []

let callback: IOHIDReportCallback = { _, _, _, _, reportID, report, length in
    let r = Array(UnsafeBufferPointer(start: report, count: length))
    guard let id = r.first else { return }
    counts[id, default: 0] += 1
    if (id == 0x02 || id == 0x10) && r.count >= 10 && (r[1] & 0x20) != 0 && r[1] != 0x80 {
        let x = (Int(r[3]) | Int(r[2]) << 8) << 1 | Int((r[9] >> 1) & 1)
        let y = (Int(r[5]) | Int(r[4]) << 8) << 1 | Int(r[9] & 1)
        let p = UInt32(r[6]) << 3 | UInt32((r[7] & 0xC0) >> 5) | UInt32(r[1] & 1)
        let tx = Int(((r[7] << 1) & 0x7E) | (r[8] >> 7)) - 64
        let ty = Int(r[8] & 0x7F) - 64
        maxPressure = max(maxPressure, p)
        if Date().timeIntervalSince(lastPrint) > 0.15 {
            lastPrint = Date()
            print(String(format: "PEN  x=%6d y=%6d  pressure=%4d  tilt=(%3d,%3d)  btn1=%d btn2=%d",
                         x, y, p, tx, ty, (r[1] >> 1) & 1, (r[1] >> 2) & 1))
        }
    } else if Date().timeIntervalSince(lastPrint) > 0.5 {
        lastPrint = Date()
        let hex = r.prefix(16).map { String(format: "%02x", $0) }.joined(separator: " ")
        print("RAW  len=\(length) id=0x\(String(format: "%02x", id)): \(hex)")
    }
}

IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
    let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "?"
    let usagePage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? -1
    let usage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int ?? -1
    let maxIn = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 192
    print("FOUND \(name)  usagePage=0x\(String(usagePage, radix: 16)) usage=0x\(String(usage, radix: 16)) maxInputReport=\(maxIn)")
    let size = max(maxIn, 192)
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
    buffers.append(buf)
    IOHIDDeviceRegisterInputReportCallback(device, buf, size, callback, nil)
    if sendInit {
        let feature: [UInt8] = [0x02, 0x02]
        let res = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(0x02), feature, feature.count)
        print("INIT feature report 02 02 -> \(res == kIOReturnSuccess ? "ok" : String(format: "error 0x%08x", res))")
    }
}, nil)

IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
if openResult != kIOReturnSuccess {
    print(String(format: "OPEN FAILED 0x%08x (0xe00002e2 = not permitted: grant Input Monitoring)", openResult))
}
print("Listening for \(Int(seconds))s — hover and draw with the pen now…")
CFRunLoopRunInMode(CFRunLoopMode.defaultMode, seconds, false)
print("DONE  reports by id: \(counts.map { String(format: "0x%02x", $0.key) + "=\($0.value)" }.sorted())  maxPressure=\(maxPressure)")
