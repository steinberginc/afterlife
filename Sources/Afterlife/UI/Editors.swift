import AfterlifeCore
import SwiftUI

// MARK: - Pressure feel

struct FeelEditor: View {
    let title: String
    @Binding var feel: Double
    let live: LiveState
    /// Whether the live dot should track this tool.
    let showLive: Bool

    private var input: Double {
        showLive && live.tipDown ? Double(live.rawPressure) / Double(max(live.maxPressure, 1)) : 0
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Soft").foregroundStyle(.secondary)
                    Slider(value: $feel, in: -1...1)
                    Text("Firm").foregroundStyle(.secondary)
                }
                HStack(alignment: .bottom, spacing: 18) {
                    PressureCurveView(feel: feel, input: input, active: showLive && live.tipDown)
                        .frame(width: 240, height: 170)
                    PressureMeter(value: showLive && live.tipDown ? PressureCurve.apply(input, feel: feel) : 0)
                        .frame(width: 30, height: 170)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Press on the screen to try it.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(showLive && live.tipDown
                             ? "Pressure \(Int((PressureCurve.apply(input, feel: feel) * 100).rounded()))%"
                             : " ")
                            .font(.title3.monospacedDigit())
                        Button("Reset to default") { feel = 0 }
                            .disabled(feel == 0)
                    }
                    .frame(width: 150, alignment: .leading)
                }
            }
            .padding(8)
        } label: {
            Text(title).font(.headline)
        }
    }
}

struct PressureCurveView: View {
    let feel: Double
    let input: Double
    let active: Bool

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(.secondary.opacity(0.08)))
            for i in 1..<4 {
                let x = size.width * CGFloat(i) / 4, y = size.height * CGFloat(i) / 4
                var grid = Path()
                grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(grid, with: .color(.secondary.opacity(0.15)), lineWidth: 1)
            }
            var linear = Path()
            linear.move(to: CGPoint(x: 0, y: size.height))
            linear.addLine(to: CGPoint(x: size.width, y: 0))
            ctx.stroke(linear, with: .color(.secondary.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            var curve = Path()
            for i in 0...80 {
                let x = Double(i) / 80
                let point = CGPoint(x: x * size.width, y: (1 - PressureCurve.apply(x, feel: feel)) * size.height)
                if i == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            ctx.stroke(curve, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            if active {
                let p = CGPoint(x: input * size.width, y: (1 - PressureCurve.apply(input, feel: feel)) * size.height)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.accentColor))
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.white), lineWidth: 2)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text("Pen pressure →").font(.caption2).foregroundStyle(.secondary).padding(6)
        }
        .overlay(alignment: .topLeading) {
            Text("Output").font(.caption2).foregroundStyle(.secondary).padding(6)
        }
    }
}

struct PressureMeter: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 6).fill(.secondary.opacity(0.12))
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(colors: [.accentColor.opacity(0.6), .accentColor], startPoint: .bottom, endPoint: .top))
                    .frame(height: geo.size.height * min(max(value, 0), 1))
            }
        }
        .animation(.linear(duration: 0.05), value: value)
    }
}

struct ThresholdEditor: View {
    @Binding var threshold: Int
    let maxPressure: Int

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Light").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { Double(threshold) }, set: { threshold = Int($0) }), in: 4...300)
                    Text("Heavy").foregroundStyle(.secondary)
                }
                Text("How hard you press before the pen clicks. Lower values register faint strokes; higher values prevent accidental clicks while hovering.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
        } label: {
            Text("Click threshold").font(.headline)
        }
    }
}

struct PanSpeedEditor: View {
    @Binding var speed: Double

    var body: some View {
        GroupBox {
            HStack {
                Text("Slow").foregroundStyle(.secondary)
                Slider(value: $speed, in: 0.25...4)
                Text("Fast").foregroundStyle(.secondary)
            }
            .padding(8)
        } label: {
            Text("Pan speed").font(.headline)
        }
    }
}

// MARK: - Button actions

struct ActionEditor: View {
    @Binding var action: PenAction
    let kinds: [ActionKind]
    let pressed: Bool

    private var kind: Binding<ActionKind> {
        Binding(get: { action.kind }, set: { newKind in
            if newKind != action.kind { action = newKind.defaultAction() }
        })
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Picker("Action", selection: kind) {
                        ForEach(kinds) { k in Text(k.title).tag(k) }
                    }
                    .frame(width: 280)
                    PressedIndicator(pressed: pressed)
                }

                switch action {
                case .keystroke(let combo):
                    HStack(spacing: 10) {
                        Text("Shortcut")
                        ShortcutRecorder(combo: Binding(get: { combo }, set: { action = .keystroke($0) }))
                            .frame(width: 200, height: 28)
                    }
                case .modifiers(let modifiers):
                    ModifierToggles(modifiers: Binding(get: { modifiers }, set: { action = .modifiers($0) }))
                default:
                    EmptyView()
                }

                Text(action.kind.help)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
        } label: {
            Text("Function").font(.headline)
        }
    }
}

struct PressedIndicator: View {
    let pressed: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(pressed ? Color.accentColor : Color.secondary.opacity(0.25))
                .frame(width: 10, height: 10)
                .shadow(color: pressed ? .accentColor : .clear, radius: 5)
            Text(pressed ? "Pressed" : "Press it to test")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct ModifierToggles: View {
    @Binding var modifiers: Modifiers

    private let all: [(Modifiers, String, String)] = [
        (.command, "⌘", "Command"), (.shift, "⇧", "Shift"), (.option, "⌥", "Option"), (.control, "⌃", "Control"),
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(all, id: \.1) { modifier, symbol, name in
                Toggle(isOn: Binding(
                    get: { modifiers.contains(modifier) },
                    set: { on in if on { modifiers.insert(modifier) } else { modifiers.remove(modifier) } }
                )) {
                    Text("\(symbol) \(name)")
                }
                .toggleStyle(.button)
            }
        }
    }
}
