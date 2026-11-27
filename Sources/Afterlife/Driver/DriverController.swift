import AfterlifeCore
import AppKit
import Combine
import os

/// A value shared between the main thread and the driver queue.
final class Locked<Value> {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) { self.value = value }

    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Value) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func update(_ change: (inout Value) -> Void) {
        lock.lock()
        change(&value)
        lock.unlock()
    }
}

enum ConnectionState: Equatable {
    case searching
    case connected(String)
    case error(String)

    var title: String {
        switch self {
        case .searching: return "No supported tablet connected"
        case .connected(let name): return "\(name) connected"
        case .error(let message): return message
        }
    }
}

/// Snapshot of the pen for the UI (published at 30 Hz).
struct LiveState: Equatable {
    var inProximity = false
    var tool: PenTool = .pen
    var rawPressure = 0
    var maxPressure = 2047
    var appliedPressure = 0.0
    var tipDown = false
    var lowerPressed = false
    var upperPressed = false
    var tiltX = 0
    var tiltY = 0
}

/// Turns tablet reports into pointer, click, keyboard and scroll events according to the settings.
///
/// Threading: all pen handling runs on `queue`, a dedicated high-priority queue, so nothing the app's
/// own UI does on the main thread (a button or menu tracking the pen, a window closing) can stall the
/// pen. The main thread only publishes state for the UI. Settings and the display layout cross over as
/// locked snapshots.
final class DriverController: ObservableObject {
    @Published private(set) var connection: ConnectionState = .searching
    @Published private(set) var live = LiveState()
    @Published private(set) var displays: [DisplayInfo] = []

    let store: SettingsStore
    private let queue = DispatchQueue(label: "com.steinberginc.afterlife.driver", qos: .userInteractive)
    private lazy var device = HIDPenDevice(queue: queue)
    private let synth = EventSynthesizer()
    private let log = Logger(subsystem: "com.steinberginc.afterlife", category: "driver")

    // Shared with the main thread.
    private let settingsSnapshot: Locked<AfterlifeSettings>
    private let displaysSnapshot = Locked<[DisplayInfo]>([])
    private let liveSnapshot = Locked(LiveState())
    private var settingsSubscription: AnyCancellable?
    private var publishTimer: Timer?
    private let doubleClickInterval = NSEvent.doubleClickInterval

    // Driver-queue state below this line.
    private var model: TabletModel?
    private var settings = AfterlifeSettings()

    private enum Control: Hashable { case tip, lower, upper }

    /// Pen movement (in points) allowed while pressed before it counts as a drag.
    /// Keeps taps on buttons from turning into drags; pressure changes inside it go out as tablet-point events.
    private let tapDeadZone: CGFloat = 3

    // Pen state
    private var tool: PenTool = .pen
    private var inProximity = false
    private var lastPosted: CGPoint?
    private var held = Set<MouseButtonKind>()
    private var activeActions: [Control: PenAction] = [:]
    private var tipContact = false
    private var lowerDown = false
    private var upperDown = false
    private var lastRawPressure = 0
    private var lastTiltX = 0
    private var lastTiltY = 0
    private var pressure = 0.0
    private var tilt = (x: 0.0, y: 0.0)
    private var pressOrigin: CGPoint?
    private var dragging = false
    private var panLast: CGPoint?
    private var panRemainder = CGVector.zero
    private var clickCount: Int64 = 0
    private var lastClickTime: TimeInterval = 0
    private var lastClickPoint = CGPoint.zero

    init(store: SettingsStore) {
        self.store = store
        settingsSnapshot = Locked(store.settings)
        // @Published delivers the new value on change, on the main thread.
        settingsSubscription = store.$settings.sink { [weak self] settings in
            self?.settingsSnapshot.set(settings)
        }
    }

    // MARK: Main thread

    func start() {
        refreshDisplays()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshDisplays() }

        // These run on the driver queue.
        device.onAttach = { [weak self] model in
            guard let self else { return }
            self.model = model
            self.liveSnapshot.update { $0.maxPressure = model.maxPressure }
            self.log.notice("Attached \(model.name, privacy: .public)")
            DispatchQueue.main.async { self.connection = .connected(model.name) }
        }
        device.onDetach = { [weak self] in
            guard let self else { return }
            self.leaveProximity()
            self.model = nil
            self.log.notice("Detached")
            DispatchQueue.main.async { self.connection = .searching }
        }
        device.onReport = { [weak self] report in self?.handle(report) }

        if let error = queue.sync(execute: { device.start() }) {
            connection = .error(error)
            log.error("\(error, privacy: .public)")
        }

        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let current = self.liveSnapshot.get()
            if self.live != current { self.live = current }
        }
        RunLoop.main.add(timer, forMode: .common)
        publishTimer = timer
    }

    func refreshDisplays() {
        let all = Displays.all()
        displays = all
        displaysSnapshot.set(all)
    }

    /// Releases everything (used when the driver is disabled from the menu).
    func reset() {
        queue.async { self.leaveProximity() }
    }

    // MARK: Simulation (self-test)

    /// Feeds reports through the same path and queue the tablet uses. `completion` runs on the main thread.
    func simulate(_ reports: [[UInt8]], model: TabletModel, interval: TimeInterval = 0.012,
                  completion: @escaping () -> Void) {
        refreshDisplays()
        var pending = reports
        func next() {
            guard !pending.isEmpty else { return DispatchQueue.main.async(execute: completion) }
            handle(pending.removeFirst())
            queue.asyncAfter(deadline: .now() + interval, execute: next)
        }
        queue.async {
            self.model = model
            next()
        }
    }

    /// Tablet coordinates that map to a global screen point under the current settings.
    func tabletPosition(for point: CGPoint, model: TabletModel) -> (x: Int, y: Int) {
        let b = targetBounds()
        let fx = min(max((point.x - b.minX) / (b.width - 1), 0), 1)
        let fy = min(max((point.y - b.minY) / (b.height - 1), 0), 1)
        return (Int((fx * model.maxX).rounded()), Int((fy * model.maxY).rounded()))
    }

    /// The display the pen is currently mapped to.
    func targetDisplay() -> DisplayInfo? {
        Displays.target(for: settingsSnapshot.get().display, in: displaysSnapshot.get())
    }

    private func targetBounds() -> CGRect {
        targetDisplay()?.bounds ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
    }

    // MARK: Report handling (driver queue)

    private func handle(_ report: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let model else { return }
        settings = settingsSnapshot.get()
        guard settings.enabled else {
            leaveProximity()
            return
        }
        switch WacomReportParser.parse(report) {
        case .ignored:
            break
        case .outOfRange:
            leaveProximity()
        case .toolEntered(let newTool, let toolID, _):
            log.notice("Tool in range: \(newTool.rawValue, privacy: .public) (id 0x\(String(toolID, radix: 16), privacy: .public))")
            if inProximity && newTool != tool { leaveProximity() }
            tool = newTool
            liveSnapshot.update { $0.tool = newTool }
        case .sample(let sample):
            process(sample, model: model, settings: settings)
        }
    }

    private func process(_ s: PenSample, model: TabletModel, settings: AfterlifeSettings) {
        let raw = s.pressure ?? lastRawPressure
        let tiltX = s.tiltX ?? lastTiltX
        let tiltY = s.tiltY ?? lastTiltY
        let lower = s.lowerButton ?? lowerDown
        let upper = s.upperButton ?? upperDown
        lastRawPressure = raw
        lastTiltX = tiltX
        lastTiltY = tiltY

        let bounds = targetBounds()
        let point = CGPoint(
            x: bounds.minX + min(max(Double(s.x) / model.maxX, 0), 1) * (bounds.width - 1),
            y: bounds.minY + min(max(Double(s.y) / model.maxY, 0), 1) * (bounds.height - 1)
        )
        let feel = tool == .eraser ? settings.eraserFeel : settings.tipFeel
        pressure = PressureCurve.apply(Double(raw) / Double(model.maxPressure), feel: feel)
        // Tilt Y is inverted relative to macOS's convention.
        tilt = settings.tiltEnabled ? (Double(tiltX) / 64, -Double(tiltY) / 64) : (0, 0)

        if !inProximity {
            inProximity = true
            log.notice("Proximity enter: \(self.tool.rawValue, privacy: .public)")
            synth.proximity(entering: true, tool: tool, at: point)
            synth.proximityMouse(entering: true, tool: tool, at: point, delta: delta(to: point))
            lastPosted = point
        }

        var posted = false
        let threshold = max(settings.tipThreshold, 2)
        let contact = tipContact ? raw > threshold / 2 : raw > threshold
        if contact != tipContact {
            tipContact = contact
            let action: PenAction
            if contact {
                let configured = tool == .eraser ? settings.eraserAction : .click
                action = configured == .erase ? .click : configured
            } else {
                action = activeActions[.tip] ?? .click
            }
            perform(action, control: .tip, down: contact, at: point)
            posted = true
        }
        if lower != lowerDown {
            lowerDown = lower
            perform(lower ? settings.lowerButton : (activeActions[.lower] ?? .disabled), control: .lower, down: lower, at: point)
            posted = true
        }
        if upper != upperDown {
            upperDown = upper
            perform(upper ? settings.upperButton : (activeActions[.upper] ?? .disabled), control: .upper, down: upper, at: point)
            posted = true
        }
        if !posted { move(to: point) }

        liveSnapshot.set(LiveState(
            inProximity: true, tool: tool, rawPressure: raw, maxPressure: model.maxPressure,
            appliedPressure: tipContact ? pressure : 0, tipDown: tipContact,
            lowerPressed: lower, upperPressed: upper, tiltX: tiltX, tiltY: tiltY
        ))
    }

    // MARK: Actions

    private func perform(_ action: PenAction, control: Control, down: Bool, at point: CGPoint) {
        activeActions[control] = down ? action : nil
        let fromTip = control == .tip
        switch action {
        case .click, .erase: mouse(.left, down: down, at: point, fromTip: fromTip)
        case .rightClick: mouse(.right, down: down, at: point, fromTip: fromTip)
        case .middleClick: mouse(.center, down: down, at: point, fromTip: fromTip)
        case .back: mouse(.back, down: down, at: point, fromTip: fromTip)
        case .forward: mouse(.forward, down: down, at: point, fromTip: fromTip)
        case .doubleClick:
            if down { doubleClick(at: point) }
        case .pan:
            panLast = down ? point : nil
            panRemainder = .zero
        case .keystroke(let combo):
            if down { synth.keystroke(combo) }
        case .modifiers(let modifiers):
            synth.setModifiers(modifiers, held: down)
        case .disabled:
            break
        }
    }

    private func mouse(_ button: MouseButtonKind, down: Bool, at point: CGPoint, fromTip: Bool) {
        if down { held.insert(button) } else { held.remove(button) }
        // A press starts at the current pointer position; a release happens where the pointer is.
        let location = down ? point : (lastPosted ?? point)
        if down && pressOrigin == nil {
            pressOrigin = location
            dragging = false
        }
        var clickState: Int64 = 1
        if button == .left {
            clickState = down ? registerClick(at: location) : max(clickCount, 1)
        }
        let p = down ? (fromTip ? pressure : 1.0) : 0
        post(button.eventType(down: down), button: button, clickState: clickState, at: location, pressure: p)
        if held.isEmpty {
            pressOrigin = nil
            dragging = false
        }
    }

    private func doubleClick(at point: CGPoint) {
        for count in 1...2 {
            post(.leftMouseDown, button: .left, clickState: Int64(count), at: point, pressure: 1)
            post(.leftMouseUp, button: .left, clickState: Int64(count), at: point, pressure: 0)
        }
    }

    private func move(to point: CGPoint) {
        if let last = panLast {
            let speed = settings.panSpeed
            let dx = (point.x - last.x) * speed + panRemainder.dx
            let dy = (point.y - last.y) * speed + panRemainder.dy
            let ix = dx.rounded(.towardZero), iy = dy.rounded(.towardZero)
            panRemainder = CGVector(dx: dx - ix, dy: dy - iy)
            if ix != 0 || iy != 0 { synth.scroll(dx: Int32(ix), dy: Int32(iy)) }
            panLast = point
            return
        }
        let p = held.contains(.left) ? (tipContact ? pressure : 1.0) : 0

        guard !held.isEmpty else {
            guard point != lastPosted else { return }
            post(.mouseMoved, button: .left, clickState: 0, at: point, pressure: 0)
            return
        }

        // Pressed: stay put (pressure-only updates) until the pen leaves the dead zone.
        if !dragging, let origin = pressOrigin {
            if hypot(point.x - origin.x, point.y - origin.y) < tapDeadZone {
                synth.tabletPoint(pointerState(at: origin, pressure: p))
                return
            }
            dragging = true
        }
        let button = held.contains(.left) ? MouseButtonKind.left
            : held.sorted(by: { $0.rawValue < $1.rawValue }).first ?? .left
        post(button.dragType, button: button, clickState: max(clickCount, 1), at: point, pressure: p)
    }

    private func post(_ type: CGEventType, button: MouseButtonKind, clickState: Int64, at point: CGPoint, pressure: Double) {
        synth.mouse(type, button: button, clickState: clickState, state: pointerState(at: point, pressure: pressure))
        lastPosted = point
    }

    private func pointerState(at point: CGPoint, pressure: Double) -> PointerState {
        var buttons: Int64 = 0
        if held.contains(.left) { buttons |= 1 }
        if held.contains(.right) { buttons |= 2 }
        if held.contains(.center) { buttons |= 4 }
        return PointerState(point: point, delta: delta(to: point),
                            pressure: pressure, tiltX: tilt.x, tiltY: tilt.y, tabletButtons: buttons)
    }

    private func delta(to point: CGPoint) -> CGVector {
        let last = lastPosted ?? point
        return CGVector(dx: point.x - last.x, dy: point.y - last.y)
    }

    private func registerClick(at point: CGPoint) -> Int64 {
        let now = ProcessInfo.processInfo.systemUptime
        let near = hypot(point.x - lastClickPoint.x, point.y - lastClickPoint.y) < 6
        clickCount = (now - lastClickTime < doubleClickInterval && near) ? clickCount + 1 : 1
        lastClickTime = now
        lastClickPoint = point
        return clickCount
    }

    private func leaveProximity() {
        guard inProximity else { return }
        let point = lastPosted ?? .zero
        for (control, action) in activeActions {
            perform(action, control: control, down: false, at: point)
        }
        activeActions.removeAll()
        held.removeAll()
        tipContact = false
        lowerDown = false
        upperDown = false
        panLast = nil
        pressOrigin = nil
        dragging = false
        synth.releaseModifiers()
        synth.proximity(entering: false, tool: tool, at: point)
        synth.proximityMouse(entering: false, tool: tool, at: point, delta: .zero)
        log.notice("Proximity leave: \(self.tool.rawValue, privacy: .public)")
        inProximity = false
        liveSnapshot.update { $0 = LiveState(tool: tool, maxPressure: $0.maxPressure) }
    }
}
