import AfterlifeCore
import SwiftUI

struct StatusPane: View {
    @ObservedObject var driver: DriverController
    @ObservedObject var store: SettingsStore
    @ObservedObject var permissions: PermissionsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PaneHeader(title: "Status", subtitle: "Connection, permissions and startup.")

                GroupBox {
                    VStack(alignment: .leading, spacing: 14) {
                        StatusRow(
                            ok: { if case .connected = driver.connection { return true } else { return false } }(),
                            title: driver.connection.title,
                            detail: "Supported: " + TabletModel.supported.map(\.name).joined(separator: ", ")
                        )
                        Divider()
                        StatusRow(ok: permissions.inputMonitoring, title: "Input Monitoring",
                                  detail: "Lets Afterlife read the pen.") {
                            Button("Open Settings") {
                                permissions.requestInputMonitoring()
                                PermissionsModel.openInputMonitoringSettings()
                            }
                        }
                        StatusRow(ok: permissions.accessibility, title: "Accessibility",
                                  detail: "Lets Afterlife move the pointer, click and send shortcuts.") {
                            Button("Open Settings") {
                                permissions.requestAccessibility()
                                PermissionsModel.openAccessibilitySettings()
                            }
                        }
                        if !permissions.allGranted {
                            Text("After switching a permission on, macOS may ask to quit and reopen Afterlife. Choose Quit & Reopen.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                }
                .frame(maxWidth: 620)

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Pen enabled", isOn: $store.settings.enabled)
                        Toggle("Open Afterlife at login", isOn: Binding(
                            get: { permissions.openAtLogin },
                            set: { permissions.setOpenAtLogin($0) }
                        ))
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: 620)

                Text("Afterlife \(version) · Open source · Not affiliated with or endorsed by Wacom.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(32)
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

private struct StatusRow<Accessory: View>: View {
    let ok: Bool
    let title: String
    let detail: String
    let accessory: Accessory

    init(ok: Bool, title: String, detail: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.ok = ok
        self.title = title
        self.detail = detail
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.title2)
                .foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !ok { accessory }
        }
    }
}
