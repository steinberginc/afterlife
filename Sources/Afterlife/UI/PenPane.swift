import AfterlifeCore
import SwiftUI

enum PenPart: String, CaseIterable, Identifiable {
    case eraser, upper, lower, tip
    var id: String { rawValue }

    var title: String {
        switch self {
        case .eraser: return "Eraser"
        case .upper: return "Upper button"
        case .lower: return "Lower button"
        case .tip: return "Pen tip"
        }
    }

    var subtitle: String {
        switch self {
        case .eraser: return "The back end of the pen."
        case .upper: return "Side switch, further from the tip."
        case .lower: return "Side switch, closer to the tip."
        case .tip: return "Pressure feel and click sensitivity."
        }
    }
}

struct PenPane: View {
    @ObservedObject var driver: DriverController
    @ObservedObject var store: SettingsStore
    @State private var part: PenPart = .tip

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 36) {
                PenDiagram(selection: $part, settings: store.settings, live: driver.live)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 22) {
                    PaneHeader(title: part.title, subtitle: part.subtitle)
                    editor
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(32)
        }
    }

    @ViewBuilder private var editor: some View {
        switch part {
        case .tip:
            FeelEditor(
                title: "Tip feel",
                feel: $store.settings.tipFeel,
                live: driver.live,
                showLive: driver.live.tool == .pen
            )
            ThresholdEditor(threshold: $store.settings.tipThreshold, maxPressure: driver.live.maxPressure)
            Toggle("Send pen tilt to apps", isOn: $store.settings.tiltEnabled)
        case .lower:
            ActionEditor(action: $store.settings.lowerButton, kinds: ActionKind.forSideButtons,
                         pressed: driver.live.lowerPressed)
        case .upper:
            ActionEditor(action: $store.settings.upperButton, kinds: ActionKind.forSideButtons,
                         pressed: driver.live.upperPressed)
            if store.settings.upperButton == .pan || store.settings.lowerButton == .pan {
                PanSpeedEditor(speed: $store.settings.panSpeed)
            }
        case .eraser:
            ActionEditor(action: $store.settings.eraserAction, kinds: ActionKind.forEraser,
                         pressed: driver.live.tool == .eraser && driver.live.tipDown)
            if store.settings.eraserAction == .erase {
                FeelEditor(
                    title: "Eraser feel",
                    feel: $store.settings.eraserFeel,
                    live: driver.live,
                    showLive: driver.live.tool == .eraser
                )
            }
        }
    }
}

// MARK: - Pen illustration

struct PenDiagram: View {
    @Binding var selection: PenPart
    let settings: AfterlifeSettings
    let live: LiveState

    private let penWidth: CGFloat = 46

    var body: some View {
        VStack(spacing: 0) {
            row(.eraser, height: 58) {
                TopRounded(radius: 21)
                    .fill(metal(eraserGlow))
                    .overlay(TopRounded(radius: 21).stroke(outline(.eraser), lineWidth: 2))
                    .padding(.horizontal, 3)
            }
            row(nil, height: 8) {
                Rectangle().fill(LinearGradient(colors: [.gray.opacity(0.9), .white.opacity(0.7), .gray],
                                                 startPoint: .leading, endPoint: .trailing))
            }
            row(nil, height: 150) { Rectangle().fill(barrel) }
            row(.upper, height: 44) { buttonSlice(pressed: live.upperPressed, part: .upper) }
            row(.lower, height: 44) { buttonSlice(pressed: live.lowerPressed, part: .lower) }
            row(nil, height: 86) {
                Rectangle().fill(grip)
                    .overlay(VStack(spacing: 7) {
                        ForEach(0..<9, id: \.self) { _ in
                            Rectangle().fill(.black.opacity(0.25)).frame(height: 1.5)
                        }
                    }.padding(.vertical, 8))
            }
            row(.tip, height: 88) {
                VStack(spacing: 0) {
                    Cone()
                        .fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.08), Color(white: 0.2)],
                                             startPoint: .leading, endPoint: .trailing))
                        .overlay(Cone().stroke(outline(.tip), lineWidth: 2))
                        .frame(height: 68)
                    Capsule()
                        .fill(tipGlow > 0 ? Color.accentColor : Color(white: 0.12))
                        .frame(width: 7, height: 20)
                        .shadow(color: .accentColor.opacity(tipGlow), radius: 4 + 14 * tipGlow)
                }
            }
        }
        .animation(.easeOut(duration: 0.08), value: live)
    }

    // MARK: Rows

    /// Selectable parts are real buttons (they tolerate pen jitter, unlike tap gestures).
    @ViewBuilder
    private func row<Shape: View>(_ part: PenPart?, height: CGFloat, @ViewBuilder shape: () -> Shape) -> some View {
        let content = HStack(spacing: 12) {
            shape().frame(width: penWidth, height: height)
            Group {
                if let part { callout(part) } else { Color.clear }
            }
            .frame(width: 150, alignment: .leading)
        }
        .frame(height: height)
        .contentShape(Rectangle())

        if let part {
            Button { selection = part } label: { content }
                .buttonStyle(.plain)
                .help("Configure the \(part.title.lowercased())")
        } else {
            content
        }
    }

    private func callout(_ part: PenPart) -> some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(selection == part ? Color.accentColor : Color.secondary.opacity(0.4))
                .frame(width: 22, height: 1.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(part.title)
                    .font(.callout.weight(selection == part ? .semibold : .regular))
                    .foregroundStyle(selection == part ? Color.accentColor : Color.primary)
                Text(summary(part))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func summary(_ part: PenPart) -> String {
        switch part {
        case .tip: return "Click · \(feelName(settings.tipFeel))"
        case .lower: return settings.lowerButton.summary
        case .upper: return settings.upperButton.summary
        case .eraser: return settings.eraserAction.summary
        }
    }

    private func feelName(_ feel: Double) -> String {
        switch feel {
        case ..<(-0.33): return "soft"
        case 0.33...: return "firm"
        default: return "medium"
        }
    }

    private func buttonSlice(pressed: Bool, part: PenPart) -> some View {
        Rectangle().fill(barrel)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .fill(pressed ? Color.accentColor : Color(white: 0.32))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(outline(part), lineWidth: 2))
                    .shadow(color: pressed ? .accentColor.opacity(0.8) : .clear, radius: 8)
                    .frame(width: 18, height: 34)
            )
    }

    // MARK: Styling

    private var tipGlow: Double {
        live.tool == .pen && live.tipDown ? 0.35 + 0.65 * live.appliedPressure : 0
    }

    private var eraserGlow: Double {
        guard live.inProximity, live.tool == .eraser else { return 0 }
        return live.tipDown ? 0.4 + 0.6 * live.appliedPressure : 0.25
    }

    private var barrel: LinearGradient {
        LinearGradient(colors: [Color(white: 0.34), Color(white: 0.16), Color(white: 0.09), Color(white: 0.24)],
                       startPoint: .leading, endPoint: .trailing)
    }

    private var grip: LinearGradient {
        LinearGradient(colors: [Color(white: 0.26), Color(white: 0.11), Color(white: 0.06), Color(white: 0.18)],
                       startPoint: .leading, endPoint: .trailing)
    }

    private func metal(_ glow: Double) -> LinearGradient {
        if glow > 0 {
            return LinearGradient(colors: [.accentColor.opacity(0.6 + 0.4 * glow), .accentColor.opacity(0.35 + 0.4 * glow)],
                                  startPoint: .leading, endPoint: .trailing)
        }
        return LinearGradient(colors: [Color(white: 0.55), Color(white: 0.3), Color(white: 0.2), Color(white: 0.42)],
                              startPoint: .leading, endPoint: .trailing)
    }

    private func outline(_ part: PenPart) -> Color {
        selection == part ? .accentColor : .clear
    }
}

/// Rectangle with rounded top corners (the eraser cap).
struct TopRounded: Shape {
    var radius: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(center: CGPoint(x: r.minX + radius, y: r.minY + radius), radius: radius,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - radius, y: r.minY + radius), radius: radius,
                 startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Tapered front section of the pen.
struct Cone: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX + 7, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX - 7, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
