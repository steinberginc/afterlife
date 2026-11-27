import Foundation

/// Keyboard modifiers, independent of AppKit/CoreGraphics so settings stay portable.
public struct Modifiers: OptionSet, Codable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let shift = Modifiers(rawValue: 1 << 2)
    public static let command = Modifiers(rawValue: 1 << 3)

    /// Mac-standard symbol order: ⌃⌥⇧⌘.
    public var symbols: String {
        var s = ""
        if contains(.control) { s += "⌃" }
        if contains(.option) { s += "⌥" }
        if contains(.shift) { s += "⇧" }
        if contains(.command) { s += "⌘" }
        return s
    }
}

public struct KeyCombo: Codable, Hashable {
    /// macOS virtual key code (kVK_*).
    public var keyCode: UInt16
    public var modifiers: Modifiers
    /// Human-readable key name captured when the shortcut was recorded.
    public var keyName: String

    public init(keyCode: UInt16, modifiers: Modifiers, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
    }

    public var display: String { modifiers.symbols + keyName }

    public static let undo = KeyCombo(keyCode: 0x06, modifiers: .command, keyName: "Z")
}

/// What a pen control does.
public enum PenAction: Codable, Hashable {
    case click
    case rightClick
    case middleClick
    case doubleClick
    case back
    case forward
    /// Hold and move the pen to scroll.
    case pan
    case keystroke(KeyCombo)
    /// Hold these modifiers while the control is pressed.
    case modifiers(Modifiers)
    /// Eraser end only: draw with the eraser (apps switch to their eraser tool).
    case erase
    case disabled

    public var kind: ActionKind {
        switch self {
        case .click: return .click
        case .rightClick: return .rightClick
        case .middleClick: return .middleClick
        case .doubleClick: return .doubleClick
        case .back: return .back
        case .forward: return .forward
        case .pan: return .pan
        case .keystroke: return .keystroke
        case .modifiers: return .modifiers
        case .erase: return .erase
        case .disabled: return .disabled
        }
    }

    public var summary: String {
        switch self {
        case .keystroke(let combo): return combo.display
        case .modifiers(let m): return m.isEmpty ? "No modifier" : "Hold \(m.symbols)"
        default: return kind.title
        }
    }
}

/// The action types, for pickers.
public enum ActionKind: String, CaseIterable, Identifiable {
    case click, rightClick, middleClick, doubleClick, back, forward, pan, keystroke, modifiers, erase, disabled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .click: return "Click"
        case .rightClick: return "Right click"
        case .middleClick: return "Middle click"
        case .doubleClick: return "Double click"
        case .back: return "Back"
        case .forward: return "Forward"
        case .pan: return "Pan / Scroll"
        case .keystroke: return "Keystroke…"
        case .modifiers: return "Modifier key…"
        case .erase: return "Erase"
        case .disabled: return "Disabled"
        }
    }

    public var help: String {
        switch self {
        case .click: return "Acts like the primary mouse button."
        case .rightClick: return "Opens context menus."
        case .middleClick: return "Middle mouse button (opens links in new tabs, pans in 3D apps)."
        case .doubleClick: return "One press sends a double click."
        case .back: return "Mouse button 4: Back in browsers and Finder."
        case .forward: return "Mouse button 5: Forward in browsers and Finder."
        case .pan: return "Hold and move the pen to scroll the window under it."
        case .keystroke: return "Sends a keyboard shortcut, like ⌘Z for undo."
        case .modifiers: return "Holds modifier keys while pressed, like Shift for straight lines."
        case .erase: return "Apps that support erasers (Photoshop, Krita, Procreate-style apps) switch to their eraser."
        case .disabled: return "Does nothing."
        }
    }

    public func defaultAction() -> PenAction {
        switch self {
        case .click: return .click
        case .rightClick: return .rightClick
        case .middleClick: return .middleClick
        case .doubleClick: return .doubleClick
        case .back: return .back
        case .forward: return .forward
        case .pan: return .pan
        case .keystroke: return .keystroke(.undo)
        case .modifiers: return .modifiers(.shift)
        case .erase: return .erase
        case .disabled: return .disabled
        }
    }

    public static let forSideButtons: [ActionKind] =
        [.click, .rightClick, .middleClick, .doubleClick, .back, .forward, .pan, .keystroke, .modifiers, .disabled]
    public static let forEraser: [ActionKind] =
        [.erase, .click, .rightClick, .middleClick, .doubleClick, .keystroke, .modifiers, .disabled]
}

public enum DisplaySelection: Codable, Hashable {
    /// The pen display if one is connected, otherwise the main display.
    case automatic
    case display(uuid: String)
}

public struct AfterlifeSettings: Codable, Equatable {
    public var enabled = true
    /// -1 soft ... +1 firm.
    public var tipFeel = 0.0
    /// Raw pressure needed to register a click.
    public var tipThreshold = 24
    public var eraserFeel = 0.0
    public var lowerButton: PenAction = .rightClick
    public var upperButton: PenAction = .middleClick
    public var eraserAction: PenAction = .erase
    public var tiltEnabled = true
    public var display: DisplaySelection = .automatic
    public var panSpeed = 1.0

    public init() {}

    /// Tolerant decoding: missing or unreadable keys fall back to defaults,
    /// so settings survive app updates that add new options.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AfterlifeSettings()
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? d.enabled
        tipFeel = (try? c.decodeIfPresent(Double.self, forKey: .tipFeel)) ?? d.tipFeel
        tipThreshold = (try? c.decodeIfPresent(Int.self, forKey: .tipThreshold)) ?? d.tipThreshold
        eraserFeel = (try? c.decodeIfPresent(Double.self, forKey: .eraserFeel)) ?? d.eraserFeel
        lowerButton = (try? c.decodeIfPresent(PenAction.self, forKey: .lowerButton)) ?? d.lowerButton
        upperButton = (try? c.decodeIfPresent(PenAction.self, forKey: .upperButton)) ?? d.upperButton
        eraserAction = (try? c.decodeIfPresent(PenAction.self, forKey: .eraserAction)) ?? d.eraserAction
        tiltEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .tiltEnabled)) ?? d.tiltEnabled
        display = (try? c.decodeIfPresent(DisplaySelection.self, forKey: .display)) ?? d.display
        panSpeed = (try? c.decodeIfPresent(Double.self, forKey: .panSpeed)) ?? d.panSpeed
    }
}
