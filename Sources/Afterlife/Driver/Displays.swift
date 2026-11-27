import AfterlifeCore
import AppKit

struct DisplayInfo: Identifiable, Equatable {
    /// Stable across reboots (CGDisplay UUID).
    let id: String
    let displayID: CGDirectDisplayID
    let name: String
    /// Global coordinates, top-left origin (same space as CGEvent locations).
    let bounds: CGRect
    let isPenDisplay: Bool
    let isMain: Bool
}

enum Displays {
    /// EDID vendor code Wacom pen displays report ("WAC").
    static let wacomVendor: UInt32 = 0x5C23

    static func all() -> [DisplayInfo] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let id = CGDirectDisplayID(number.uint32Value)
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)
                .flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? } ?? "display-\(id)"
            return DisplayInfo(
                id: uuid,
                displayID: id,
                name: screen.localizedName,
                bounds: CGDisplayBounds(id),
                isPenDisplay: CGDisplayVendorNumber(id) == wacomVendor,
                isMain: CGDisplayIsMain(id) != 0
            )
        }
    }

    static func target(for selection: DisplaySelection, in displays: [DisplayInfo]) -> DisplayInfo? {
        if case .display(let uuid) = selection, let chosen = displays.first(where: { $0.id == uuid }) {
            return chosen
        }
        return displays.first(where: \.isPenDisplay) ?? displays.first(where: \.isMain) ?? displays.first
    }
}
