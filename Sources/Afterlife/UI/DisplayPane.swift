import AfterlifeCore
import SwiftUI

struct DisplayPane: View {
    @ObservedObject var driver: DriverController
    @ObservedObject var store: SettingsStore

    private var target: DisplayInfo? { Displays.target(for: store.settings.display, in: driver.displays) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PaneHeader(title: "Display", subtitle: "Choose which screen the pen controls.")

                DisplayMap(displays: driver.displays, target: target)
                    .frame(height: 240)
                    .frame(maxWidth: 620)

                GroupBox {
                    Picker("", selection: $store.settings.display) {
                        Text("Automatic: \(autoName)").tag(DisplaySelection.automatic)
                        ForEach(driver.displays) { d in
                            Text(d.name + (d.isPenDisplay ? " (pen display)" : ""))
                                .tag(DisplaySelection.display(uuid: d.id))
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text("Map the pen to").font(.headline)
                }
                .frame(maxWidth: 620)
            }
            .padding(32)
        }
    }

    private var autoName: String {
        Displays.target(for: .automatic, in: driver.displays)?.name ?? "pen display"
    }
}

struct DisplayMap: View {
    let displays: [DisplayInfo]
    let target: DisplayInfo?

    var body: some View {
        Canvas { ctx, size in
            guard !displays.isEmpty else { return }
            let union = displays.map(\.bounds).reduce(displays[0].bounds) { $0.union($1) }
            let scale = min((size.width - 40) / union.width, (size.height - 40) / union.height)
            let offset = CGPoint(x: (size.width - union.width * scale) / 2, y: (size.height - union.height * scale) / 2)

            for d in displays {
                let r = CGRect(
                    x: offset.x + (d.bounds.minX - union.minX) * scale,
                    y: offset.y + (d.bounds.minY - union.minY) * scale,
                    width: d.bounds.width * scale,
                    height: d.bounds.height * scale
                ).insetBy(dx: 3, dy: 3)
                let selected = d.id == target?.id
                let shape = Path(roundedRect: r, cornerRadius: 8)
                ctx.fill(shape, with: .color(selected ? .accentColor.opacity(0.85) : .secondary.opacity(0.18)))
                ctx.stroke(shape, with: .color(selected ? .accentColor : .secondary.opacity(0.4)), lineWidth: selected ? 2 : 1)
                ctx.draw(
                    Text(d.name).font(.callout.weight(.medium)).foregroundColor(selected ? .white : .primary),
                    at: CGPoint(x: r.midX, y: r.midY - 8)
                )
                ctx.draw(
                    Text("\(Int(d.bounds.width))×\(Int(d.bounds.height))").font(.caption)
                        .foregroundColor(selected ? .white.opacity(0.85) : .secondary),
                    at: CGPoint(x: r.midX, y: r.midY + 10)
                )
                if selected {
                    ctx.draw(Text(Image(systemName: "pencil.tip")).font(.title3).foregroundColor(.white),
                             at: CGPoint(x: r.maxX - 18, y: r.minY + 18))
                }
            }
        }
    }
}
