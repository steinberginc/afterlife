import AfterlifeCore
import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = SettingsStore()
    private lazy var driver = DriverController(store: store)
    private let permissions = PermissionsModel()
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var selfTest: SelfTest?

    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let enabledItem = NSMenuItem(title: "Pen Enabled", action: #selector(toggleEnabled), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.contains("--selftest") {
            selfTest = SelfTest(mode: .window)
            selfTest?.run()
            return
        }
        if let i = args.firstIndex(of: "--stroke"), args.count > i + 2,
           let x = Double(args[i + 1]), let y = Double(args[i + 2]) {
            let tool: PenTool = args.count > i + 3 && args[i + 3] == "eraser" ? .eraser : .pen
            selfTest = SelfTest(mode: .stroke(CGPoint(x: x, y: y), tool))
            selfTest?.run()
            return
        }
        if let i = args.firstIndex(of: "--tap"), args.count > i + 2,
           let x = Double(args[i + 1]), let y = Double(args[i + 2]) {
            selfTest = SelfTest(mode: .tap(CGPoint(x: x, y: y)))
            selfTest?.run()
            return
        }

        // One driver at a time.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != NSRunningApplication.current && !$0.isTerminated }
        if !others.isEmpty {
            NSApp.terminate(nil)
            return
        }

        setUpStatusItem()
        driver.start()

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "launchedBefore") {
            defaults.set(true, forKey: "launchedBefore")
            try? SMAppService.mainApp.register()
            permissions.refresh()
            showSettings()
        } else if !permissions.allGranted {
            showSettings()
        }
        if !permissions.accessibility { permissions.requestAccessibility() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "pencil.tip", accessibilityDescription: "Afterlife")
        image?.isTemplate = true
        item.button?.image = image

        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        enabledItem.target = self
        menu.addItem(enabledItem)
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Afterlife", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        permissions.refresh()
        statusLine.title = permissions.allGranted ? driver.connection.title : "Permissions needed — open Settings"
        enabledItem.state = store.settings.enabled ? .on : .off
    }

    @objc private func toggleEnabled() {
        store.settings.enabled.toggle()
        if !store.settings.enabled { driver.reset() }
    }

    // MARK: Settings window

    @objc func showSettings() {
        if window == nil {
            let root = RootView(driver: driver, store: store, permissions: permissions)
            let w = NSWindow(contentViewController: NSHostingController(rootView: root))
            w.title = "Afterlife"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 960, height: 660))
            w.isReleasedWhenClosed = false
            w.delegate = self
            // Reopen where the user last put it; the first time, open on the screen with the pointer
            // (the pen display when opened with the pen).
            if !w.setFrameUsingName("AfterlifeSettings") {
                let pointer = NSEvent.mouseLocation
                let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
                if let visible = screen?.visibleFrame {
                    w.setFrameOrigin(NSPoint(x: visible.midX - w.frame.width / 2, y: visible.midY - w.frame.height / 2))
                }
            }
            w.setFrameAutosaveName("AfterlifeSettings")
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
