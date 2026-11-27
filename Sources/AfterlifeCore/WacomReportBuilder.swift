import Foundation

/// Builds reports in the tablet's own format. Used to simulate the pen in self-tests and unit tests;
/// `WacomReportParser.parse(WacomReportBuilder.sample(...))` round-trips.
public enum WacomReportBuilder {
    public static func toolEnter(_ tool: PenTool) -> [UInt8] {
        // Pro Pen (0x842); its eraser end reports 0x84A (bit 7 of byte 3).
        [0x10, 0xC2, 0x84, tool == .eraser ? 0xA0 : 0x20, 0x05, 0x78, 0x00, 0x90, 0x00, 0x00]
    }

    public static func outOfRange() -> [UInt8] {
        [0x10, 0x80, 0, 0, 0, 0, 0, 0, 0, 0]
    }

    public static func sample(x: Int, y: Int, pressure: Int, tiltX: Int = 0, tiltY: Int = 0,
                              lower: Bool = false, upper: Bool = false) -> [UInt8] {
        let p = min(max(pressure, 0), 2047)
        let hx = max(x, 0) >> 1, hy = max(y, 0) >> 1
        let tx = UInt8(clamping: min(max(tiltX + 64, 0), 127))
        let ty = UInt8(clamping: min(max(tiltY + 64, 0), 127))
        var r = [UInt8](repeating: 0, count: 10)
        r[0] = 0x10
        r[1] = 0xE0 | (lower ? 0x02 : 0) | (upper ? 0x04 : 0) | UInt8(p & 1)
        r[2] = UInt8((hx >> 8) & 0xFF)
        r[3] = UInt8(hx & 0xFF)
        r[4] = UInt8((hy >> 8) & 0xFF)
        r[5] = UInt8(hy & 0xFF)
        r[6] = UInt8((p >> 3) & 0xFF)
        r[7] = UInt8(((p >> 1) & 0x3) << 6) | (tx >> 1)
        r[8] = ((tx & 1) << 7) | ty
        r[9] = UInt8(((max(x, 0) & 1) << 1) | (max(y, 0) & 1))
        return r
    }
}
