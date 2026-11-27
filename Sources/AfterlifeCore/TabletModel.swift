import Foundation

/// A pen tablet Afterlife knows how to drive.
///
/// To add a tablet: find its pen interface's USB product ID (System Information → USB),
/// confirm its reports decode with `tools/probe.swift`, then add an entry here.
/// Coordinate and pressure ranges for many Wacom models are listed in
/// OpenTabletDriver's configuration files.
public struct TabletModel: Equatable {
    public let name: String
    public let vendorID: Int
    /// USB product IDs of the pen (digitizer) interface.
    public let penProductIDs: [Int]
    /// Highest X/Y value the digitizer reports.
    public let maxX: Double
    public let maxY: Double
    /// Highest raw pressure value.
    public let maxPressure: Int
    /// Feature report that switches the tablet from generic mouse mode into Wacom report mode.
    public let modeSwitchReport: [UInt8]

    public static let supported: [TabletModel] = [
        TabletModel(
            name: "Cintiq 27QHD",
            vendorID: 0x056A,
            penProductIDs: [0x032A, 0x032B],  // DTK-2700, DTH-2700 (Touch)
            maxX: 120_140,
            maxY: 67_800,
            maxPressure: 2047,
            modeSwitchReport: [0x02, 0x02]
        ),
    ]

    public static func model(forProductID productID: Int) -> TabletModel? {
        supported.first { $0.penProductIDs.contains(productID) }
    }
}
