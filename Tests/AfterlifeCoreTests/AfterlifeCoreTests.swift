import XCTest
@testable import AfterlifeCore

final class ReportParserTests: XCTestCase {
    /// Captured from a real Cintiq 27QHD Touch when the Pro Pen tip came into range.
    let penEnter: [UInt8] = [0x10, 0xC2, 0x84, 0x20, 0x05, 0x78, 0x00, 0x90, 0x00, 0x00]

    func testToolEnterIdentifiesPen() {
        guard case let .toolEntered(tool, toolID, _) = WacomReportParser.parse(penEnter) else {
            return XCTFail("expected tool-enter report")
        }
        XCTAssertEqual(tool, .pen)
        XCTAssertEqual(toolID & 0xFFFF, 0x842)  // Wacom Pro Pen
    }

    func testToolEnterIdentifiesEraser() {
        var eraser = penEnter
        eraser[3] |= 0x80  // eraser end sets bit 7 of byte 3 (tool ID 0x84A)
        guard case let .toolEntered(tool, toolID, _) = WacomReportParser.parse(eraser) else {
            return XCTFail("expected tool-enter report")
        }
        XCTAssertEqual(tool, .eraser)
        XCTAssertEqual(toolID & 0xFFFF, 0x84A)
    }

    func testOutOfRange() {
        XCTAssertEqual(WacomReportParser.parse([0x10, 0x80, 0, 0, 0, 0, 0, 0, 0, 0]), .outOfRange)
    }

    func testStatusAndForeignReportsIgnored() {
        XCTAssertEqual(WacomReportParser.parse([0x10, 0x20, 0, 0, 0, 0, 0, 0, 0, 0]), .ignored)
        XCTAssertEqual(WacomReportParser.parse([0x11, 0x80, 0, 0, 0x03, 0x62, 0, 0x03, 0xFD, 0xA4]), .ignored)
        XCTAssertEqual(WacomReportParser.parse([0x10, 0xE0]), .ignored)
    }

    func testPositionPressureTiltButtons() {
        // x = 0x4567 << 1 | 1, y = 0x1234 << 1 | 0, pressure = 0xAB << 3 | 0b10 << 1 | 1,
        // tilt x = 0x20 - 64, tilt y = 0x50 - 64, lower button down.
        let pressureHigh: UInt8 = 0xAB
        let byte7: UInt8 = 0b1000_0000 | (0x20 >> 1)          // pressure bits 2:1 = 0b10, tilt x high bits
        let byte8: UInt8 = ((0x20 & 1) << 7) | 0x50            // tilt x low bit, tilt y
        let report: [UInt8] = [0x10, 0xE0 | 0x02 | 0x01, 0x45, 0x67, 0x12, 0x34, pressureHigh, byte7, byte8, 0b10]
        guard case let .sample(s) = WacomReportParser.parse(report) else { return XCTFail("expected sample") }
        XCTAssertEqual(s.x, 0x4567 << 1 | 1)
        XCTAssertEqual(s.y, 0x1234 << 1)
        XCTAssertEqual(s.pressure, (0xAB << 3) | (0b10 << 1) | 1)
        XCTAssertEqual(s.tiltX, 0x20 - 64)
        XCTAssertEqual(s.tiltY, 0x50 - 64)
        XCTAssertEqual(s.lowerButton, true)
        XCTAssertEqual(s.upperButton, false)
    }

    func testMaxPressureDecodes() {
        let report: [UInt8] = [0x10, 0xE1, 0, 0, 0, 0, 0xFF, 0xC0, 0x40, 0]
        guard case let .sample(s) = WacomReportParser.parse(report) else { return XCTFail("expected sample") }
        XCTAssertEqual(s.pressure, 2047)
    }

    func testBuilderRoundTrips() {
        for (x, y, p, tx, ty, lower, upper) in [(0, 0, 0, -64, -64, false, false),
                                                 (120_139, 67_799, 2047, 63, 63, true, true),
                                                 (54_321, 12_345, 777, -20, 31, false, true)] {
            let report = WacomReportBuilder.sample(x: x, y: y, pressure: p, tiltX: tx, tiltY: ty, lower: lower, upper: upper)
            XCTAssertEqual(WacomReportParser.parse(report), .sample(PenSample(
                x: x, y: y, pressure: p, tiltX: tx, tiltY: ty, lowerButton: lower, upperButton: upper)))
        }
        guard case let .toolEntered(tool, _, _) = WacomReportParser.parse(WacomReportBuilder.toolEnter(.eraser)) else {
            return XCTFail("expected tool-enter report")
        }
        XCTAssertEqual(tool, .eraser)
        XCTAssertEqual(WacomReportParser.parse(WacomReportBuilder.outOfRange()), .outOfRange)
    }

    func testCintiqModelLookup() {
        XCTAssertEqual(TabletModel.model(forProductID: 0x032B)?.name, "Cintiq 27QHD")
        XCTAssertNil(TabletModel.model(forProductID: 0x0331))  // ExpressKey Remote is not a pen
    }
}

final class PressureCurveTests: XCTestCase {
    func testEndpointsAndLinearity() {
        XCTAssertEqual(PressureCurve.apply(0, feel: 0.7), 0)
        XCTAssertEqual(PressureCurve.apply(1, feel: -0.7), 1)
        XCTAssertEqual(PressureCurve.apply(0.5, feel: 0), 0.5, accuracy: 1e-9)
    }

    func testSoftIsStrongerThanFirm() {
        XCTAssertGreaterThan(PressureCurve.apply(0.3, feel: -1), PressureCurve.apply(0.3, feel: 1))
    }

    func testClampsInput() {
        XCTAssertEqual(PressureCurve.apply(2, feel: 0), 1)
        XCTAssertEqual(PressureCurve.apply(-1, feel: 0), 0)
    }
}

final class SettingsTests: XCTestCase {
    func testRoundTrip() throws {
        var s = AfterlifeSettings()
        s.lowerButton = .keystroke(KeyCombo(keyCode: 0x06, modifiers: [.command, .shift], keyName: "Z"))
        s.upperButton = .modifiers([.option])
        s.display = .display(uuid: "ABC")
        s.tipFeel = -0.4
        let decoded = try JSONDecoder().decode(AfterlifeSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(decoded, s)
    }

    func testMissingKeysFallBackToDefaults() throws {
        let decoded = try JSONDecoder().decode(AfterlifeSettings.self, from: Data(#"{"tipFeel":0.5}"#.utf8))
        XCTAssertEqual(decoded.tipFeel, 0.5)
        XCTAssertEqual(decoded.lowerButton, .rightClick)
        XCTAssertEqual(decoded.eraserAction, .erase)
    }

    func testShortcutDisplay() {
        XCTAssertEqual(KeyCombo(keyCode: 0x06, modifiers: [.command, .shift], keyName: "Z").display, "⇧⌘Z")
    }
}
