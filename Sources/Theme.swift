import SwiftUI
import AppKit

// Design tokens and shared controls. The app always renders in dark mode.

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
}

enum Palette {
    static let canvas = Color(hex: 0x0C0D11)
    static let sidebar = Color(hex: 0x101116)
    static let panel = Color(hex: 0x15171C)
    static let raised = Color(hex: 0x1D2028)
    static let control = Color(hex: 0x262A33)
    /// Matches the backdrop of the controller renders so they blend without a seam.
    static let stage = Color(hex: 0x101115)
    static let line = Color.white.opacity(0.07)
    static let lineStrong = Color.white.opacity(0.13)
    static let text = Color(hex: 0xEDEFF3)
    static let text2 = Color(hex: 0xA0A6B2)
    static let text3 = Color(hex: 0x666C78)
    static let accent = Color(hex: 0x3D8BFF)
    static let accentHi = Color(hex: 0x82B5FF)
    static let remap = Color(hex: 0x9D8CFF)
    static let macro = Color(hex: 0xF2A93B)
    static let desktop = Color(hex: 0x2CCFB7)
    static let danger = Color(hex: 0xFF6159)
    static let live = Color(hex: 0x34D399)
}

let studioTint = Palette.accent

// MARK: - Surfaces

struct PanelSurface: ViewModifier {
    var radius: CGFloat = 14
    var fill: Color = Palette.panel
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.04)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension View {
    func panel(radius: CGFloat = 14, fill: Color = Palette.panel) -> some View {
        modifier(PanelSurface(radius: radius, fill: fill))
    }
    func card(padding: CGFloat = 20) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

struct CardHeader<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    var tint: Color = Palette.accent
    @ViewBuilder var accessory: () -> Accessory
    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(tint == Palette.accent ? Palette.accentHi : tint)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14)))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            accessory()
        }
    }
}

extension CardHeader where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil, icon: String? = nil, tint: Color = Palette.accent) {
        self.init(title: title, subtitle: subtitle, icon: icon, tint: tint, accessory: { EmptyView() })
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.text3)
    }
}

struct RowDivider: View {
    var body: some View { Rectangle().fill(Palette.line).frame(height: 1) }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 7
    var glow = false
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .shadow(color: glow ? color.opacity(0.8) : .clear, radius: glow ? 4 : 0)
    }
}

struct Chip: View {
    let text: String
    var tint: Color = Palette.text2
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint == Palette.text2 ? Palette.text2 : tint)
            .padding(.horizontal, 8).frame(height: 20)
            .background(Capsule().fill(tint.opacity(tint == Palette.text2 ? 0.1 : 0.14)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.22)))
    }
}

// MARK: - Buttons

struct StudioButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, destructive }
    var kind: Kind = .secondary
    var small = false
    var wide = false
    func makeBody(configuration: Configuration) -> some View {
        StudioButtonBody(configuration: configuration, kind: kind, small: small, wide: wide)
    }
}

private struct StudioButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: StudioButtonStyle.Kind
    let small: Bool
    let wide: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    var body: some View {
        configuration.label
            .labelStyle(TightLabelStyle())
            .font(.system(size: small ? 12 : 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, small ? 11 : 15)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: small ? 28 : 34)
            .foregroundStyle(foreground)
            .background(RoundedRectangle(cornerRadius: small ? 8 : 9, style: .continuous).fill(background))
            .overlay(RoundedRectangle(cornerRadius: small ? 8 : 9, style: .continuous).strokeBorder(border, lineWidth: 1))
            .shadow(color: kind == .primary && enabled ? Palette.accent.opacity(0.28) : .clear, radius: 8, y: 2)
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && enabled ? 0.98 : 1)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .destructive: return Palette.danger
        case .secondary: return Palette.text
        case .ghost: return hovering && enabled ? Palette.text : Palette.text2
        }
    }
    private var background: Color {
        let pressed = configuration.isPressed && enabled, hot = hovering && enabled
        switch kind {
        case .primary: return pressed ? Color(hex: 0x2C73E6) : (hot ? Color(hex: 0x549AFF) : Palette.accent)
        case .secondary: return Color.white.opacity(pressed ? 0.13 : (hot ? 0.1 : 0.065))
        case .ghost: return Color.white.opacity(pressed ? 0.09 : (hot ? 0.06 : 0))
        case .destructive: return Palette.danger.opacity(pressed ? 0.22 : (hot ? 0.16 : 0.1))
        }
    }
    private var border: Color {
        switch kind {
        case .primary: return Color.white.opacity(0.16)
        case .secondary: return Color.white.opacity(0.08)
        case .ghost: return .clear
        case .destructive: return Palette.danger.opacity(0.28)
        }
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 11.5, weight: .semibold))
            configuration.title
        }
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hovering && enabled ? Palette.text : Palette.text2)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hovering && enabled ? 0.09 : 0.045)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .opacity(enabled ? 1 : 0.38)
        .onHover { hovering = $0 }
    }
}

// MARK: - Segmented control

struct Segmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var fill = false
    var small = false
    @Namespace private var space
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, item in
                let on = item.0 == selection
                Button {
                    guard !on else { return }
                    withAnimation(.snappy(duration: 0.22)) { selection = item.0 }
                } label: {
                    Text(item.1)
                        .font(.system(size: small ? 11.5 : 12.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Palette.text : Palette.text2)
                        .lineLimit(1)
                        .padding(.horizontal, small ? 10 : 13)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .frame(height: small ? 24 : 28)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: small ? 6 : 7, style: .continuous)
                                    .fill(Palette.control)
                                    .overlay(RoundedRectangle(cornerRadius: small ? 6 : 7, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
                                    .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: small ? 8 : 10, style: .continuous).fill(Color.black.opacity(0.3)))
        .overlay(RoundedRectangle(cornerRadius: small ? 8 : 10, style: .continuous).strokeBorder(Palette.line))
        .opacity(enabled ? 1 : 0.42)
    }
}

// MARK: - Slider

struct ValueSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var tint: Color = Palette.accent
    @State private var dragging = false
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    private let knob: CGFloat = 16
    var body: some View {
        GeometryReader { geo in
            let span = max(1, geo.size.width - knob)
            let clamped = min(max(value, range.lowerBound), range.upperBound)
            let fraction = CGFloat((clamped - range.lowerBound) / max(0.0001, range.upperBound - range.lowerBound))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.09)).frame(height: 5)
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.6), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: fraction * span + knob / 2, height: 5)
                Circle()
                    .fill(Color(hex: 0xF3F5F9))
                    .frame(width: knob, height: knob)
                    .overlay(Circle().strokeBorder(tint, lineWidth: dragging ? 2.5 : 0))
                    .shadow(color: .black.opacity(0.5), radius: 2.5, y: 1)
                    .scaleEffect(dragging ? 1.14 : (hovering && enabled ? 1.06 : 1))
                    .offset(x: fraction * span)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    guard enabled else { return }
                    dragging = true
                    let t = Double(min(max(0, (drag.location.x - knob / 2) / span), 1))
                    let raw = range.lowerBound + t * (range.upperBound - range.lowerBound)
                    let snapped = min(range.upperBound, max(range.lowerBound, (raw / step).rounded() * step))
                    if snapped != value { value = snapped }
                }
                .onEnded { _ in dragging = false })
        }
        .frame(height: 22)
        .opacity(enabled ? 1 : 0.38)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: dragging)
        .accessibilityRepresentation { Slider(value: $value, in: range, step: step) }
    }
}

/// A labelled slider row for cards: title on the left, slider, then the formatted value.
struct SliderRow: View {
    let title: String
    var detail: String? = nil
    let value: Int
    let range: ClosedRange<Int>
    var labelWidth: CGFloat = 112
    var tint: Color = Palette.accent
    var display: (Int) -> String = { "\($0)" }
    let set: (Int) -> Void
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(Palette.text)
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(Palette.text3) }
            }
            .frame(width: labelWidth, alignment: .leading)
            ValueSlider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }),
                        range: Double(range.lowerBound)...Double(range.upperBound), tint: tint)
            Text(display(value))
                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Palette.text2)
                .frame(width: 62, alignment: .trailing)
        }
        .padding(.vertical, 7)
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: () -> Control
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(Palette.text)
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.vertical, 10)
    }
}

/// A compact stepper: minus, value, plus.
struct NumberStepper: View {
    let value: Int
    let range: ClosedRange<Int>
    var step = 1
    var unit = ""
    let set: (Int) -> Void
    var body: some View {
        HStack(spacing: 0) {
            stepButton("minus", enabled: value > range.lowerBound) { set(max(range.lowerBound, value - step)) }
            Text("\(value)\(unit)")
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.text)
                .frame(minWidth: 44)
            stepButton("plus", enabled: value < range.upperBound) { set(min(range.upperBound, value + step)) }
        }
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.3)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
    }
    private func stepButton(_ symbol: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(enabled ? Palette.text2 : Palette.text3.opacity(0.5))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled)
    }
}

/// A pop-up menu styled to match the rest of the controls.
struct MenuPicker<Value: Hashable>: View {
    let options: [(Value, String)]
    let selection: Value
    var fallback = ""
    let choose: (Value) -> Void
    var body: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, item in
                Button { choose(item.0) } label: {
                    if item.0 == selection { Label(item.1, systemImage: "checkmark") } else { Text(item.1) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(options.first { $0.0 == selection }?.1 ?? fallback)
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.text)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 11).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.065)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Key caps

struct KeyCap: View {
    let text: String
    var symbol: String? = nil
    var size: CGFloat = 28
    var tint: Color? = nil
    var selected = false
    var body: some View {
        let long = text.count > 2
        Group {
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.36, weight: .bold))
            } else {
                Text(text)
                    .font(.system(size: long ? size * 0.3 : size * 0.42, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .foregroundStyle(selected ? Color.white : (tint ?? Palette.text))
        .padding(.horizontal, long && symbol == nil ? size * 0.2 : 0)
        .frame(minWidth: size, minHeight: size, maxHeight: size)
        .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(selected ? AnyShapeStyle(Palette.accent.gradient) : AnyShapeStyle(Color(hex: 0x23262E))))
        .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.white.opacity(selected ? 0.3 : 0.15), Color.white.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom)))
        .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
    }
}

// MARK: - Window dragging (the title bar is hidden)

struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                if action == "Minimize" { window.performMiniaturize(nil) } else if action != "None" { window.performZoom(nil) }
                return
            }
            window.performDrag(with: event)
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
