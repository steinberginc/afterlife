import AfterlifeCore
import AppKit
import SwiftUI

/// What an app actually received, as seen by AppKit.
final class TestPadModel: ObservableObject {
    @Published var pressure = 0.0
    @Published var tiltX = 0.0
    @Published var tiltY = 0.0
    @Published var tool = "—"
    /// nil until the first stroke; then whether events carried tablet data.
    @Published var tabletEvents: Bool?
    @Published var clearRequests = 0
}

struct TestPane: View {
    @ObservedObject var driver: DriverController
    @StateObject private var model = TestPadModel()

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                PaneHeader(title: "Test Area", subtitle: "Draw with the pen and the eraser. Stroke width follows pressure.")
                PressureCanvasView(model: model)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator))
                HStack {
                    Spacer()
                    Button("Clear") { model.clearRequests += 1 }
                }
            }

            VStack(alignment: .leading, spacing: 18) {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Readout(label: "Pressure", value: "\(Int((model.pressure * 100).rounded()))%")
                        PressureMeter(value: model.pressure).frame(height: 10)
                        Readout(label: "Tilt", value: String(format: "%.2f, %.2f", model.tiltX, model.tiltY))
                        Readout(label: "Tool", value: model.tool)
                        verdict
                    }
                    .padding(6)
                } label: {
                    Text("What apps receive").font(.headline)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Readout(label: "Raw pressure", value: "\(driver.live.rawPressure) / \(driver.live.maxPressure)")
                        Readout(label: "Raw tilt", value: "\(driver.live.tiltX), \(driver.live.tiltY)")
                        Readout(label: "In range", value: driver.live.inProximity
                                ? (driver.live.tool == .eraser ? "Eraser" : "Pen") : "No")
                        Readout(label: "Lower button", value: driver.live.lowerPressed ? "Pressed" : "—")
                        Readout(label: "Upper button", value: driver.live.upperPressed ? "Pressed" : "—")
                    }
                    .padding(6)
                } label: {
                    Text("What the tablet sends").font(.headline)
                }
            }
            .frame(width: 250)
        }
        .padding(32)
    }

    @ViewBuilder private var verdict: some View {
        switch model.tabletEvents {
        case .some(true):
            Label("Tablet events with pressure", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .some(false):
            Label("Plain mouse events (no pressure)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .none:
            Label("Draw to check", systemImage: "scribble").foregroundStyle(.secondary)
        }
    }
}

private struct Readout: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }
}

struct PressureCanvasView: NSViewRepresentable {
    @ObservedObject var model: TestPadModel

    func makeNSView(context: Context) -> PressureCanvas {
        PressureCanvas(model: model)
    }

    func updateNSView(_ canvas: PressureCanvas, context: Context) {
        if canvas.clearRequests != model.clearRequests {
            canvas.clearRequests = model.clearRequests
            canvas.clear()
        }
    }
}

final class PressureCanvas: NSView {
    private struct Stroke {
        var points: [(point: CGPoint, pressure: CGFloat)]
        var eraser: Bool
    }

    private let model: TestPadModel
    private var strokes: [Stroke] = []
    private var eraser = false
    private var monitor: Any?
    var clearRequests = 0

    init(model: TestPadModel) {
        self.model = model
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .tabletProximity) { [weak self] event in
            if event.isEnteringProximity {
                self?.eraser = event.pointingDeviceType == .eraser
                self?.model.tool = event.pointingDeviceType == .eraser ? "Eraser" : "Pen"
            }
            return event
        }
    }

    func clear() {
        strokes.removeAll()
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        strokes.append(Stroke(points: [], eraser: eraser))
        add(event)
    }

    override func mouseDragged(with event: NSEvent) { add(event) }

    override func mouseUp(with event: NSEvent) {
        model.pressure = 0
    }

    private func add(_ event: NSEvent) {
        let tablet = event.subtype == .tabletPoint
        let pressure = CGFloat(event.pressure)
        model.pressure = Double(pressure)
        model.tabletEvents = tablet
        if tablet {
            model.tiltX = Double(event.tilt.x)
            model.tiltY = Double(event.tilt.y)
        }
        guard !strokes.isEmpty else { return }
        strokes[strokes.count - 1].points.append((convert(event.locationInWindow, from: nil), pressure))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Dot grid
        NSColor.separatorColor.withAlphaComponent(0.35).setFill()
        stride(from: CGFloat(20), to: bounds.width, by: 24).forEach { x in
            stride(from: CGFloat(20), to: bounds.height, by: 24).forEach { y in
                NSBezierPath(ovalIn: NSRect(x: x - 1, y: y - 1, width: 2, height: 2)).fill()
            }
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setLineCap(.round)
        for stroke in strokes {
            ctx.setBlendMode(stroke.eraser ? .clear : .normal)
            ctx.setStrokeColor(NSColor.labelColor.cgColor)
            if stroke.points.count == 1, let p = stroke.points.first {
                let r = 1 + p.pressure * 9
                ctx.fillEllipse(in: CGRect(x: p.point.x - r, y: p.point.y - r, width: r * 2, height: r * 2))
            }
            for (a, b) in zip(stroke.points, stroke.points.dropFirst()) {
                ctx.setLineWidth((stroke.eraser ? 14 : 1) + (a.pressure + b.pressure) / 2 * (stroke.eraser ? 30 : 18))
                ctx.move(to: a.point)
                ctx.addLine(to: b.point)
                ctx.strokePath()
            }
        }
        ctx.endTransparencyLayer()
    }
}
