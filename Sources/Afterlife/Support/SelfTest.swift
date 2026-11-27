import AfterlifeCore
import AppKit

/// Diagnostics that simulate the pen by feeding tablet-format reports through the real driver path
/// (parser → DriverController → event synthesis), so no one needs to be at the tablet.
///
/// `--selftest`: draws a pen stroke and an eraser stroke into a window of its own, records what AppKit
/// delivers and writes `~/Library/Logs/Afterlife/selftest.json`.
/// `--stroke X Y [pen|eraser]`: draws a pressure-ramp stroke starting at global point (X, Y) in whatever
/// app is there (top-left origin coordinates), for checking third-party apps.
/// `--tap X Y`: a pen tap (with realistic pressure and jitter) at global point (X, Y).
final class SelfTest: NSObject {
    enum Mode {
        case window
        case stroke(CGPoint, PenTool)
        case tap(CGPoint)
    }

    static let reportURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Afterlife/selftest.json")

    private let mode: Mode
    private let store = SettingsStore()
    private lazy var driver = DriverController(store: store)
    private let model = TabletModel.supported[0]
    private var window: NSWindow?
    private var monitor: Any?
    private var records: [[String: Any]] = []
    private var strokeRecordCount = 0
    private var originalMouse = CGPoint.zero
    private var ownButton: NSButton?
    private var ownButtonPressed = false
    private var windowClosed = false
    private var finished = false

    // Raw pressures (0–2047) pressed during each simulated stroke.
    private let penRaw = [300, 500, 700, 900, 1100, 1300, 1500, 1700, 1900]
    private let eraserRaw = [600, 1200, 1800]

    init(mode: Mode) {
        self.mode = mode
        super.init()
    }

    func run() {
        originalMouse = CGEvent(source: nil)?.location ?? .zero
        driver.refreshDisplays()
        switch mode {
        case .window:
            openWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.runWindowTest() }
        case .stroke(let start, let tool):
            let ramp = stride(from: 150, through: 2000, by: 115).map { $0 }
            let end = CGPoint(x: start.x + CGFloat(ramp.count) * 20, y: start.y)
            guard let problem = unsafe(points: [start, end], within: nil) else {
                driver.simulate(strokeReports(tool: tool, start: start, raw: ramp, step: 20), model: model) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
                }
                return
            }
            abort(problem)
        case .tap(let point):
            if let problem = unsafe(points: [point], within: nil) { return abort(problem) }
            driver.simulate(tapReports(at: point), model: model) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
            }
        }
    }

    /// Simulated strokes must land exactly where intended. Anything outside the mapped display would be
    /// clamped to its edge and click whatever is there, so refuse instead.
    private func unsafe(points: [CGPoint], within area: CGRect?) -> String? {
        guard let display = driver.targetDisplay() else { return "No display to map the pen to." }
        for p in points {
            if !display.bounds.insetBy(dx: 1, dy: 1).contains(p) {
                return "Point \(p) is outside the pen's display \(display.name) \(display.bounds)."
            }
            if let area, !area.insetBy(dx: 4, dy: 4).contains(p) {
                return "Point \(p) is outside the test window \(area)."
            }
        }
        return nil
    }

    private func abort(_ problem: String) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        writeReport(["pass": false, "aborted": problem])
        NSApp.terminate(nil)
    }

    private func writeReport(_ report: [String: Any]) {
        try? FileManager.default.createDirectory(at: Self.reportURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Self.reportURL)
        }
    }

    // MARK: Simulated strokes

    private func strokeReports(tool: PenTool, start: CGPoint, raw: [Int], step: CGFloat) -> [[UInt8]] {
        func sample(_ point: CGPoint, _ pressure: Int) -> [UInt8] {
            let t = driver.tabletPosition(for: point, model: model)
            return WacomReportBuilder.sample(x: t.x, y: t.y, pressure: pressure, tiltX: 16, tiltY: -26)
        }
        var reports = [WacomReportBuilder.toolEnter(tool)]
        reports += Array(repeating: sample(start, 0), count: 20)  // hover ~250 ms before touching, like a hand
        reports.append(sample(start, raw[0]))                     // tip down
        reports.append(sample(start, raw[0] + 150))               // pressure change, no movement
        for (i, pressure) in raw.enumerated() {
            reports.append(sample(CGPoint(x: start.x + CGFloat(i + 1) * step, y: start.y), pressure))
        }
        let end = CGPoint(x: start.x + CGFloat(raw.count) * step, y: start.y)
        reports += [sample(end, 0), sample(end, 0), WacomReportBuilder.outOfRange()]
        return reports
    }

    /// A pen tap the way a hand makes one: hover, press with rising pressure and a pixel of jitter, lift.
    private func tapReports(at point: CGPoint) -> [[UInt8]] {
        func sample(_ p: CGPoint, _ pressure: Int) -> [UInt8] {
            let t = driver.tabletPosition(for: p, model: model)
            return WacomReportBuilder.sample(x: t.x, y: t.y, pressure: pressure)
        }
        var reports = [WacomReportBuilder.toolEnter(.pen)]
        reports += Array(repeating: sample(point, 0), count: 20)
        for (i, pressure) in [200, 450, 700, 900, 1000, 950, 800, 500].enumerated() {
            reports.append(sample(CGPoint(x: point.x + CGFloat(i % 2), y: point.y + CGFloat((i / 2) % 2)), pressure))
        }
        reports += [sample(point, 0), sample(point, 0), WacomReportBuilder.outOfRange()]
        return reports
    }

    // MARK: Window self-test

    private func openWindow() {
        NSApp.setActivationPolicy(.regular)
        // Open on the display the pen maps to, so simulated strokes land in this window.
        let target = driver.targetDisplay()?.displayID
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == target
        } ?? NSScreen.screens[0]
        let size = NSSize(width: 560, height: 300)
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                           width: size.width, height: size.height)
        let w = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Afterlife self-test (a few seconds)"
        w.isReleasedWhenClosed = false
        let content = TargetView()
        // Pen taps on this button and on the window's close button run AppKit tracking loops on the main
        // thread, the situation that used to stall the driver.
        let button = NSButton(title: "Tap target", target: self, action: #selector(ownButtonAction))
        button.frame = NSRect(x: 20, y: 16, width: 130, height: 32)
        content.addSubview(button)
        ownButton = button
        w.contentView = content
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: nil) {
            [weak self] _ in self?.windowClosed = true
        }
        w.acceptsMouseMovedEvents = true
        w.level = .floating
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.tabletProximity, .tabletPoint, .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            self?.record(event)
            return event
        }
    }

    private func runWindowTest() {
        guard let window, let content = window.contentView else { return }
        let rect = window.convertToScreen(content.convert(content.bounds, to: nil))
        let primaryHeight = NSScreen.screens[0].frame.height
        let center = CGPoint(x: rect.midX, y: primaryHeight - rect.midY)
        let area = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
        let penStart = CGPoint(x: center.x - 150, y: center.y - 40)
        let eraserStart = CGPoint(x: center.x - 150, y: center.y + 40)
        let corners = [penStart, CGPoint(x: penStart.x + CGFloat(penRaw.count) * 25, y: penStart.y),
                       eraserStart, CGPoint(x: eraserStart.x + CGFloat(eraserRaw.count) * 25, y: eraserStart.y)]
        if let problem = unsafe(points: corners, within: area) { return abort(problem) }
        let reports = strokeReports(tool: .pen, start: penStart, raw: penRaw, step: 25)
            + strokeReports(tool: .eraser, start: eraserStart, raw: eraserRaw, step: 25)
        guard let button = ownButton, let close = window.standardWindowButton(.closeButton) else { return }
        let buttonPoint = Self.globalCenter(of: button)
        let closePoint = Self.globalCenter(of: close)
        if let problem = unsafe(points: [buttonPoint, closePoint], within: nil) { return abort(problem) }

        // Watchdog off the main thread: if a tap deadlocks, still report and quit.
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, !self.finished else { return }
            self.writeReport(["pass": false, "aborted": "Timed out: a pen tap on the app's own control stalled."])
            exit(1)
        }

        driver.simulate(reports, model: model, interval: 0.025) {
            self.strokeRecordCount = self.records.count
            self.driver.simulate(self.tapReports(at: buttonPoint), model: self.model) {
                self.driver.simulate(self.tapReports(at: closePoint), model: self.model) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.finishWindowTest() }
                }
            }
        }
    }

    @objc private func ownButtonAction() {
        ownButtonPressed = true
    }

    private static func globalCenter(of view: NSView) -> CGPoint {
        guard let window = view.window else { return .zero }
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        return CGPoint(x: rect.midX, y: NSScreen.screens[0].frame.height - rect.midY)
    }

    private func record(_ e: NSEvent) {
        var r: [String: Any] = ["type": Self.name(e.type)]
        switch e.type {
        case .tabletProximity:
            r["entering"] = e.isEnteringProximity
            r["pointer"] = Self.name(e.pointingDeviceType)
            r["capabilityMask"] = e.capabilityMask
            r["deviceID"] = e.deviceID
        case .tabletPoint:
            r["pressure"] = Self.round(Double(e.pressure))
        default:
            switch e.subtype {
            case .tabletProximity:
                r["subtype"] = "tabletProximity"
                r["entering"] = e.isEnteringProximity
                r["pointer"] = Self.name(e.pointingDeviceType)
            case .tabletPoint:
                r["subtype"] = "tabletPoint"
                r["pressure"] = Self.round(Double(e.pressure))
                r["tiltX"] = Self.round(Double(e.tilt.x))
                r["tiltY"] = Self.round(Double(e.tilt.y))
            default:
                r["subtype"] = "mouse"
                r["pressure"] = Self.round(Double(e.pressure))
            }
        }
        records.append(r)
    }

    private func finishWindowTest() {
        finished = true
        if let monitor { NSEvent.removeMonitor(monitor) }
        CGWarpMouseCursorPosition(originalMouse)

        let settings = store.settings
        func expected(_ raw: [Int], feel: Double) -> [Double] {
            // AppKit carries pressure at 1/255 resolution, hence the 0.015 tolerance below.
            raw.map { Self.round(PressureCurve.apply(Double($0) / Double(model.maxPressure), feel: feel)) }
        }
        let penExpected = expected(penRaw, feel: settings.tipFeel)
        let eraserExpected = expected(eraserRaw, feel: settings.eraserFeel)

        var tool = "unknown"
        var drags: [String: [Double]] = [:]
        var standaloneProximity: [String] = []
        var mouseProximity: [String] = []
        var tabletPoints = 0
        var plainDrags = 0
        var tilts = Set<String>()
        for r in records.prefix(strokeRecordCount) {
            let type = r["type"] as? String
            if type == "tabletProximity", r["entering"] as? Bool == true, let p = r["pointer"] as? String {
                tool = p
                standaloneProximity.append(p)
            } else if r["subtype"] as? String == "tabletProximity", r["entering"] as? Bool == true,
                      let p = r["pointer"] as? String {
                mouseProximity.append(p)
            } else if type == "tabletPoint" {
                tabletPoints += 1
            } else if type == "leftMouseDragged", let p = r["pressure"] as? Double {
                drags[tool, default: []].append(p)
                if r["subtype"] as? String != "tabletPoint" { plainDrags += 1 }
                if let x = r["tiltX"] as? Double, let y = r["tiltY"] as? Double { tilts.insert("\(x),\(y)") }
            }
        }
        func maxError(_ a: [Double], _ b: [Double]) -> Double {
            a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? 0 : 1
        }
        let checks: [String: Bool] = [
            "penPressure": maxError(drags["pen"] ?? [], penExpected) <= 0.015,
            "eraserPressure": maxError(drags["eraser"] ?? [], eraserExpected) <= 0.015,
            "eraserProximity": standaloneProximity == ["pen", "eraser"],
            "proximityInMouseEvents": mouseProximity == ["pen", "eraser"],
            "pressureWithoutMovementIsTabletPoint": tabletPoints >= 2,
            "allDragsCarryTabletData": plainDrags == 0,
            "tilt": tilts == ["0.25,0.41"],
            "penTapOnOwnButton": ownButtonPressed,
            "penTapOnOwnCloseButton": windowClosed,
        ]
        let report: [String: Any] = [
            "pass": !checks.values.contains(false),
            "checks": checks,
            "penPressureExpected": penExpected,
            "penPressureReceived": drags["pen"] ?? [],
            "eraserPressureExpected": eraserExpected,
            "eraserPressureReceived": drags["eraser"] ?? [],
            "standaloneProximity": standaloneProximity,
            "mouseProximity": mouseProximity,
            "tilts": Array(tilts),
            "events": records,
        ]
        writeReport(report)
        NSApp.terminate(nil)
    }

    // MARK: Helpers

    private static func round(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    private static func name(_ type: NSEvent.EventType) -> String {
        switch type {
        case .tabletProximity: return "tabletProximity"
        case .tabletPoint: return "tabletPoint"
        case .mouseMoved: return "mouseMoved"
        case .leftMouseDown: return "leftMouseDown"
        case .leftMouseDragged: return "leftMouseDragged"
        case .leftMouseUp: return "leftMouseUp"
        default: return "type\(type.rawValue)"
        }
    }

    private static func name(_ type: NSEvent.PointingDeviceType) -> String {
        switch type {
        case .pen: return "pen"
        case .eraser: return "eraser"
        case .cursor: return "cursor"
        default: return "unknown"
        }
    }

    private final class TargetView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) {}
    }
}
