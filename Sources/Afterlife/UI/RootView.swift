import AfterlifeCore
import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case pen, display, test, status
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: return "Pen"
        case .display: return "Display"
        case .test: return "Test Area"
        case .status: return "Status"
        }
    }

    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .display: return "display"
        case .test: return "scribble.variable"
        case .status: return "checkmark.shield"
        }
    }
}

struct RootView: View {
    @ObservedObject var driver: DriverController
    @ObservedObject var store: SettingsStore
    @ObservedObject var permissions: PermissionsModel
    @State private var pane: Pane = .pen

    var body: some View {
        NavigationSplitView {
            // Plain buttons rather than List(selection:): reliable for both mouse clicks and pen taps.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Pane.allCases) { p in
                    SidebarRow(pane: p, selected: pane == p) { pane = p }
                }
                Spacer(minLength: 12)
                ConnectionBadge(connection: driver.connection, live: driver.live)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
        } detail: {
            VStack(spacing: 0) {
                if !permissions.allGranted && pane != .status {
                    PermissionBanner { pane = .status }
                }
                Group {
                    switch pane {
                    case .pen: PenPane(driver: driver, store: store)
                    case .display: DisplayPane(driver: driver, store: store)
                    case .test: TestPane(driver: driver)
                    case .status: StatusPane(driver: driver, store: store, permissions: permissions)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(minWidth: 900, minHeight: 620)
    }
}

struct SidebarRow: View {
    let pane: Pane
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(pane.title, systemImage: pane.symbol)
                .font(.body.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(selected ? Color.accentColor.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ConnectionBadge: View {
    let connection: ConnectionState
    let live: LiveState

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.caption.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var color: Color {
        switch connection {
        case .connected: return live.inProximity ? .accentColor : .green
        case .searching: return .secondary
        case .error: return .orange
        }
    }

    private var name: String {
        if case .connected(let n) = connection { return n }
        return "No tablet"
    }

    private var detail: String {
        switch connection {
        case .connected:
            guard live.inProximity else { return "Ready" }
            return live.tool == .eraser ? "Eraser in range" : "Pen in range"
        case .searching: return "Connect a supported tablet"
        case .error: return "Needs permission"
        }
    }
}

struct PermissionBanner: View {
    let fix: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("Afterlife needs Input Monitoring and Accessibility permission to drive the pen.")
                .font(.callout)
            Spacer()
            Button("Fix…", action: fix)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.orange.opacity(0.12))
    }
}

struct PaneHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.weight(.semibold))
            Text(subtitle).foregroundStyle(.secondary)
        }
    }
}
