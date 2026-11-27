import AfterlifeCore
import Foundation
import IOKit.hid

/// Finds supported tablets over USB, switches them into Wacom report mode, and delivers raw reports.
///
/// Everything runs on the driver's own dispatch queue, never the main thread: a button or menu the
/// pen is holding runs a tracking loop on the main thread, and if pen input were serviced there the
/// pen's own release could never be delivered (the pointer would freeze until another device clicked).
final class HIDPenDevice {
    var onAttach: ((TabletModel) -> Void)?
    var onDetach: (() -> Void)?
    var onReport: (([UInt8]) -> Void)?

    private let queue: DispatchQueue
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    /// Starts watching for tablets. Returns an error message if the HID system refused access.
    func start() -> String? {
        let matching: [[String: Any]] = TabletModel.supported.flatMap { model in
            model.penProductIDs.map { [kIOHIDVendorIDKey: model.vendorID, kIOHIDProductIDKey: $0] }
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        // All callbacks are registered before activation, as IOHIDManager requires with a dispatch queue.
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<HIDPenDevice>.fromOpaque(context!).takeUnretainedValue().attach(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, _ in
            Unmanaged<HIDPenDevice>.fromOpaque(context!).takeUnretainedValue().onDetach?()
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, _, _, _, report, length in
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            Unmanaged<HIDPenDevice>.fromOpaque(context!).takeUnretainedValue().onReport?(bytes)
        }, context)

        // Order matters: open before activating. Opening an activated manager registers callbacks on
        // its devices after activation, which IOKit treats as a programming error and traps.
        IOHIDManagerSetDispatchQueue(manager, queue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(manager)
        guard result == kIOReturnSuccess else {
            return String(format: "Can't read the tablet (0x%08x). Allow Input Monitoring for Afterlife.", result)
        }
        return nil
    }

    private func attach(_ device: IOHIDDevice) {
        let productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
        guard let model = TabletModel.model(forProductID: productID) else { return }
        let modeSwitch = model.modeSwitchReport
        if let reportID = modeSwitch.first {
            IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), modeSwitch, modeSwitch.count)
        }
        onAttach?(model)
    }
}
