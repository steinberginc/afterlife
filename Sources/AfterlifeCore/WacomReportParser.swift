import Foundation

/// Which end of the pen is in range.
public enum PenTool: String, Codable, Equatable {
    case pen
    case eraser
}

/// One position report from the pen.
/// Optional fields are absent in reports that don't carry them; keep the previous value.
public struct PenSample: Equatable {
    public var x: Int
    public var y: Int
    /// Raw pressure, 0...model.maxPressure.
    public var pressure: Int?
    /// Raw tilt, roughly -64...63 on each axis.
    public var tiltX: Int?
    public var tiltY: Int?
    /// Side switch closest to the tip.
    public var lowerButton: Bool?
    /// Side switch further from the tip.
    public var upperButton: Bool?

    public init(x: Int, y: Int, pressure: Int?, tiltX: Int?, tiltY: Int?, lowerButton: Bool?, upperButton: Bool?) {
        self.x = x
        self.y = y
        self.pressure = pressure
        self.tiltX = tiltX
        self.tiltY = tiltY
        self.lowerButton = lowerButton
        self.upperButton = upperButton
    }
}

public enum PenReport: Equatable {
    /// A pen end came into range. Sent before the first position report.
    case toolEntered(tool: PenTool, toolID: UInt32, serial: UInt64)
    case sample(PenSample)
    case outOfRange
    case ignored
}

/// Decodes Wacom "Intuos V1" style pen reports, as used by the Cintiq 27QHD and its siblings.
///
/// Byte layout follows the Linux wacom driver (`wacom_intuos_inout` / `wacom_intuos_general`)
/// and OpenTabletDriver's `IntuosV1` parsers.
public enum WacomReportParser {
    public static func parse(_ r: [UInt8]) -> PenReport {
        guard r.count >= 10 else { return .ignored }
        guard r[0] == 0x02 || r[0] == 0x10 else { return .ignored }
        if r[0] == 0x10 && r[1] == 0x20 { return .ignored }  // status report, not pen data
        if r[1] == 0x80 { return .outOfRange }

        // Tool-enter report: identifies which tool (pen tip or eraser) is now in range.
        if r[1] & 0xFC == 0xC0 {
            let toolID = (UInt32(r[2]) << 4) | (UInt32(r[3]) >> 4)
                | (UInt32(r[7] & 0x0F) << 20) | (UInt32(r[8] & 0xF0) << 8)
            let serial = (UInt64(r[3] & 0x0F) << 28) | (UInt64(r[4]) << 20)
                | (UInt64(r[5]) << 12) | (UInt64(r[6]) << 4) | (UInt64(r[7]) >> 4)
            let tool: PenTool = r[3] & 0x80 != 0 ? .eraser : .pen
            return .toolEntered(tool: tool, toolID: toolID, serial: serial)
        }

        guard r[1] & 0x20 != 0 else { return .ignored }

        let x = ((Int(r[2]) << 8) | Int(r[3])) << 1 | Int((r[9] >> 1) & 1)
        let y = ((Int(r[4]) << 8) | Int(r[5])) << 1 | Int(r[9] & 1)

        // Secondary report (rotation / wheel data for Art Pen and airbrush): position only.
        if r[1] & 0x02 != 0 && r[1] & 0x08 != 0 {
            return .sample(PenSample(x: x, y: y, pressure: nil, tiltX: nil, tiltY: nil,
                                     lowerButton: nil, upperButton: nil))
        }

        let pressure = (Int(r[6]) << 3) | Int((r[7] & 0xC0) >> 5) | Int(r[1] & 0x01)
        let tiltX = Int(((r[7] << 1) & 0x7E) | (r[8] >> 7)) - 64
        let tiltY = Int(r[8] & 0x7F) - 64
        return .sample(PenSample(
            x: x, y: y,
            pressure: pressure,
            tiltX: tiltX, tiltY: tiltY,
            lowerButton: r[1] & 0x02 != 0,
            upperButton: r[1] & 0x04 != 0
        ))
    }
}
