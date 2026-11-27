import AfterlifeCore
import CoreGraphics
import Foundation

enum MouseButtonKind: Int, Hashable {
    case left = 0, right = 1, center = 2, back = 3, forward = 4

    var cgButton: CGMouseButton { CGMouseButton(rawValue: UInt32(rawValue)) ?? .center }

    func eventType(down: Bool) -> CGEventType {
        switch self {
        case .left: return down ? .leftMouseDown : .leftMouseUp
        case .right: return down ? .rightMouseDown : .rightMouseUp
        default: return down ? .otherMouseDown : .otherMouseUp
        }
    }

    var dragType: CGEventType {
        switch self {
        case .left: return .leftMouseDragged
        case .right: return .rightMouseDragged
        default: return .otherMouseDragged
        }
    }
}

struct PointerState {
    var point: CGPoint
    var delta: CGVector
    var pressure: Double
    var tiltX: Double
    var tiltY: Double
    /// Tablet button bits: 1 = primary, 2 = secondary, 4 = middle.
    var tabletButtons: Int64
}

/// Posts macOS tablet events that drawing apps understand.
///
/// The recipe follows OpenTabletDriver's macOS backend, which is known to work with Adobe apps:
/// a private event source, a tablet-proximity event carrying a capability mask and a non-zero
/// device ID, and mouse events with the tablet-point subtype whose device ID matches.
final class EventSynthesizer {
    /// Any stable non-zero value; apps use it to match point events to the proximity event.
    /// AppKit keeps only 16 bits of it.
    static let deviceID: Int64 = 0x4146  // "AF"
    /// device ID | abs X | abs Y | buttons | tilt X | tilt Y | pressure (Wacom capability bits).
    static let capabilityMask: Int64 = 0x001 | 0x002 | 0x004 | 0x040 | 0x080 | 0x100 | 0x400

    private let source = CGEventSource(stateID: .privateState)
    private(set) var heldModifiers: CGEventFlags = []

    // MARK: Pen

    /// Standalone tablet-proximity event (NSEventTypeTabletProximity).
    func proximity(entering: Bool, tool: PenTool, at point: CGPoint) {
        guard let e = CGEvent(source: source) else { return }
        e.type = .tabletProximity
        e.location = point
        Self.setProximityFields(e, entering: entering, tool: tool)
        e.post(tap: .cghidEventTap)
    }

    /// The same proximity data embedded in a mouse-moved event (subtype tabletProximity).
    /// Some apps, Adobe's among them, only learn about the pen this way.
    func proximityMouse(entering: Bool, tool: PenTool, at point: CGPoint, delta: CGVector) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                              mouseCursorPosition: point, mouseButton: .left) else { return }
        e.setDoubleValueField(.mouseEventDeltaX, value: delta.dx)
        e.setDoubleValueField(.mouseEventDeltaY, value: delta.dy)
        e.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletProximity.rawValue))
        Self.setProximityFields(e, entering: entering, tool: tool)
        e.flags = currentFlags()
        e.post(tap: .cghidEventTap)
    }

    /// Pressure/tilt update without moving the pointer (NSEventTypeTabletPoint).
    /// Used while the tip is down but hasn't moved, so taps on buttons aren't turned into drags.
    func tabletPoint(_ s: PointerState) {
        guard let e = CGEvent(source: source) else { return }
        e.type = .tabletPointer
        e.location = s.point
        e.setIntegerValueField(.tabletEventPointButtons, value: s.tabletButtons)
        e.setIntegerValueField(.tabletEventDeviceID, value: Self.deviceID)
        e.setDoubleValueField(.tabletEventPointPressure, value: s.pressure)
        e.setDoubleValueField(.tabletEventTiltX, value: s.tiltX)
        e.setDoubleValueField(.tabletEventTiltY, value: s.tiltY)
        e.post(tap: .cghidEventTap)
    }

    private static func setProximityFields(_ e: CGEvent, entering: Bool, tool: PenTool) {
        e.setIntegerValueField(.tabletProximityEventEnterProximity, value: entering ? 1 : 0)
        e.setIntegerValueField(.tabletProximityEventPointerType, value: tool == .eraser ? 3 : 1)  // NSPointingDeviceType
        e.setIntegerValueField(.tabletProximityEventCapabilityMask, value: capabilityMask)
        e.setIntegerValueField(.tabletProximityEventDeviceID, value: deviceID)
        e.setIntegerValueField(.tabletProximityEventPointerID, value: tool == .eraser ? 2 : 1)
        e.setIntegerValueField(.tabletProximityEventVendorPointerType, value: tool == .eraser ? 0x80A : 0x802)
    }

    func mouse(_ type: CGEventType, button: MouseButtonKind, clickState: Int64, state s: PointerState) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type,
                              mouseCursorPosition: s.point, mouseButton: button.cgButton) else { return }
        e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
        e.setIntegerValueField(.mouseEventClickState, value: clickState)
        e.setDoubleValueField(.mouseEventDeltaX, value: s.delta.dx)
        e.setDoubleValueField(.mouseEventDeltaY, value: s.delta.dy)
        e.setDoubleValueField(.mouseEventPressure, value: s.pressure)
        // Tablet fields are only kept once the subtype says this is a tablet point.
        e.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
        e.setIntegerValueField(.tabletEventPointButtons, value: s.tabletButtons)
        e.setIntegerValueField(.tabletEventDeviceID, value: Self.deviceID)
        e.setDoubleValueField(.tabletEventPointPressure, value: s.pressure)
        e.setDoubleValueField(.tabletEventTiltX, value: s.tiltX)
        e.setDoubleValueField(.tabletEventTiltY, value: s.tiltY)
        e.flags = currentFlags()
        e.post(tap: .cghidEventTap)
    }

    func scroll(dx: Int32, dy: Int32) {
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                              wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        e.flags = currentFlags()
        e.post(tap: .cghidEventTap)
    }

    // MARK: Keyboard

    func keystroke(_ combo: KeyCombo) {
        let flags = Self.flags(for: combo.modifiers).union(heldModifiers)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    func setModifiers(_ modifiers: Modifiers, held: Bool) {
        for (modifier, keyCode, flag) in Self.modifierKeys where modifiers.contains(modifier) {
            if held { heldModifiers.insert(flag) } else { heldModifiers.remove(flag) }
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: held) else { continue }
            e.type = .flagsChanged
            e.flags = currentFlags()
            e.post(tap: .cghidEventTap)
        }
    }

    func releaseModifiers() {
        let held = Self.modifierKeys.filter { heldModifiers.contains($0.2) }.map(\.0)
        setModifiers(Modifiers(held), held: false)
    }

    // MARK: Helpers

    /// Physical keyboard modifiers plus anything a pen button is holding,
    /// so Shift-drag on the keyboard still constrains strokes.
    private func currentFlags() -> CGEventFlags {
        CGEventSource.flagsState(.hidSystemState)
            .intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand])
            .union(heldModifiers)
    }

    private static let modifierKeys: [(Modifiers, CGKeyCode, CGEventFlags)] = [
        (.command, 0x37, .maskCommand),
        (.shift, 0x38, .maskShift),
        (.option, 0x3A, .maskAlternate),
        (.control, 0x3B, .maskControl),
    ]

    static func flags(for modifiers: Modifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        for (modifier, _, flag) in modifierKeys where modifiers.contains(modifier) { flags.insert(flag) }
        return flags
    }
}

private extension Modifiers {
    init(_ list: [Modifiers]) {
        self = list.reduce(into: Modifiers()) { $0.formUnion($1) }
    }
}
