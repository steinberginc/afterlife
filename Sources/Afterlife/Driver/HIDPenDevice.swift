import AfterlifeCore
import Foundation
import IOKit.hid

/// Finds supported tablets over USB, switches them into Wacom report mode, and delivers raw reports.
/// Callbacks arrive on the main run loop.
final class HIDPenDevice {
    var onAttach: ((TabletModel) -> Void)?
    var onDetach: (() -> Void)?
    var onReport: (([UInt8]) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var buffers: [UnsafeMutablePointer<UInt8>] = []
    private static let bufferSize = 256

    /// Starts watching for tablets. Returns an error message if the HID system refused access.
    func start() -> String? {
        let matching: [[String: Any]] = TabletModel.supported.flatMap { model in
            model.penProductIDs.map { [kIOHIDVendorIDKey: model.vendorID, kIOHIDProductIDKey: $0] }
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<HIDPenDevice>.fromOpaque(context!).takeUnretainedValue().attach(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, _ in
            Unmanaged<HIDPenDevice>.fromOpaque(context!).takeUnretainedValue().onDetach?()
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            return String(format: "Can't read the tablet (0x%08x). Allow Input Monitoring for Afterlife.", result)
        }
        return nil
    }

    private func attach(_ device: IOHIDDevice) {
        let productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
        guard let model = TabletModel.model(forProductID: productID) else { return }

        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.bufferSize)
        buffers.append(buffer)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, Self.bufferSize, { context, _, _, _, _, report, length in
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            Unmanaged<HIDPenDevice>.fromOpaque(context!).takeUnretainedValue().onReport?(bytes)
        }, Unmanaged.passUnretained(self).toOpaque())

        let modeSwitch = model.modeSwitchReport
        if let reportID = modeSwitch.first {
            IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), modeSwitch, modeSwitch.count)
        }
        onAttach?(model)
    }
}
