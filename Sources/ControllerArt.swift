import SwiftUI
import AppKit

// Photographic controller renders with live overlays: key hotspots, the five-zone V light bar and the status LED.

enum PadFace: Hashable { case front, back }

enum PadArt {
    static let pixelSize = CGSize(width: 1672, height: 941)
    /// The controller's bounds inside both renders.
    static let content = CGRect(x: 238, y: 58, width: 1194, height: 832)
    static let front: NSImage? = load("pad-front.jpg")
    static let back: NSImage? = load("pad-back.jpg")
    static func image(_ face: PadFace) -> NSImage? { face == .front ? front : back }
    private static func load(_ name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: nil), let image = NSImage(contentsOf: url) { return image }
        if let dir = ProcessInfo.processInfo.environment["VADER_ART_DIR"] {
            return NSImage(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
        return nil
    }
}

/// Maps render pixels into a view, fitting `focus` inside the view with an inset.
struct ArtLayout {
    let scale: CGFloat
    let origin: CGPoint
    init(size: CGSize, inset: CGFloat, focus: CGRect = PadArt.content) {
        let s = min((size.width - inset * 2) / focus.width, (size.height - inset * 2) / focus.height)
        scale = max(0.02, s)
        origin = CGPoint(x: size.width / 2 - focus.midX * scale, y: size.height / 2 - focus.midY * scale)
    }
    func point(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
    func rect(_ r: CGRect) -> CGRect {
        CGRect(x: origin.x + r.minX * scale, y: origin.y + r.minY * scale, width: r.width * scale, height: r.height * scale)
    }
    var imageFrame: CGRect { rect(CGRect(origin: .zero, size: PadArt.pixelSize)) }
}

struct PadSpot {
    enum Shape { case circle, pill, rounded, paddle }
    let id: Int
    let face: PadFace
    let center: CGPoint
    let size: CGSize
    let shape: Shape
    var angle: Double = 0
    var uid: String { "\(face)-\(id)" }

    init(_ id: Int, _ face: PadFace, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ shape: Shape, angle: Double = 0) {
        self.id = id; self.face = face; center = CGPoint(x: x, y: y); size = CGSize(width: w, height: h)
        self.shape = shape; self.angle = angle
    }

    static let all: [PadSpot] = [
        .init(10, .front, 505, 88, 176, 44, .pill, angle: -3), .init(11, .front, 1165, 88, 176, 44, .pill, angle: 3),
        .init(6, .front, 593, 170, 62, 28, .pill), .init(9, .front, 1076, 170, 62, 28, .pill),
        .init(14, .front, 513, 290, 188, 188, .circle), .init(15, .front, 1005, 478, 188, 188, .circle),
        .init(0, .front, 668, 425, 54, 56, .rounded), .init(1, .front, 724, 478, 56, 54, .rounded),
        .init(2, .front, 668, 532, 54, 56, .rounded), .init(3, .front, 612, 478, 56, 54, .rounded),
        .init(8, .front, 1157, 200, 84, 84, .circle), .init(7, .front, 1080, 278, 84, 84, .circle),
        .init(5, .front, 1232, 278, 84, 84, .circle), .init(4, .front, 1157, 355, 84, 84, .circle),
        .init(16, .front, 1245, 442, 58, 58, .circle), .init(17, .front, 1302, 495, 58, 58, .circle),
        .init(12, .back, 502, 180, 124, 120, .rounded), .init(13, .back, 1170, 180, 124, 120, .rounded),
        .init(10, .back, 632, 140, 96, 46, .pill), .init(11, .back, 1040, 140, 96, 46, .pill),
        .init(19, .back, 513, 528, 60, 190, .paddle, angle: 18), .init(18, .back, 1159, 528, 60, 190, .paddle, angle: -18),
        .init(21, .back, 727, 517, 46, 46, .rounded), .init(20, .back, 945, 517, 46, 46, .rounded),
    ]
    /// The face that should be shown for a key, keeping the current one when the key is visible on it.
    static func face(for id: Int, current: PadFace) -> PadFace? {
        let faces = all.filter { $0.id == id }.map(\.face)
        if faces.isEmpty || faces.contains(current) { return nil }
        return faces.first
    }
}

// MARK: - Key descriptions

enum KeyInfo {
    static func glyph(_ id: Int) -> String {
        switch id {
        case 4: return "A"; case 5: return "B"; case 7: return "X"; case 8: return "Y"
        case 10: return "LB"; case 11: return "RB"; case 12: return "LT"; case 13: return "RT"
        case 14: return "LS"; case 15: return "RS"; case 6: return "SEL"; case 9: return "STA"; case 27: return "HOME"
        case 16: return "C"; case 17: return "Z"; case 18: return "M1"; case 19: return "M2"; case 20: return "M3"; case 21: return "M4"
        case 0: return "↑"; case 1: return "→"; case 2: return "↓"; case 3: return "←"
        default: return PadKey.label(id)
        }
    }
    static func symbol(_ id: Int) -> String? {
        switch id {
        case 0: return "arrowtriangle.up.fill"; case 1: return "arrowtriangle.right.fill"
        case 2: return "arrowtriangle.down.fill"; case 3: return "arrowtriangle.left.fill"
        case 6: return "rectangle.on.rectangle"; case 9: return "line.3.horizontal"; case 27: return "house.fill"
        default: return nil
        }
    }
    static func title(_ id: Int) -> String {
        switch id {
        case 0: return "方向键 上"; case 1: return "方向键 右"; case 2: return "方向键 下"; case 3: return "方向键 左"
        case 18: return "M1"; case 19: return "M2"; case 20: return "M3"; case 21: return "M4"
        case 14: return "左摇杆按下"; case 15: return "右摇杆按下"
        default: return PadKey.label(id)
        }
    }
    static func detail(_ id: Int) -> String {
        switch id {
        case 18: return "右外背键"; case 19: return "左外背键"; case 20: return "右内背键"; case 21: return "左内背键"
        case 16, 17: return "右侧扩展键"
        case 0...3: return "十字方向键"
        case 4, 5, 7, 8: return "功能键"
        case 10, 11: return "肩键"
        case 12, 13: return "扳机"
        case 14, 15: return "摇杆"
        case 6, 9: return "系统键"
        default: return "按键"
        }
    }
}

enum MapKind {
    case standard, remap, macro, desktop, disabled
    var color: Color {
        switch self {
        case .standard: return Palette.text3
        case .remap: return Palette.remap
        case .macro: return Palette.macro
        case .desktop: return Palette.desktop
        case .disabled: return Palette.danger
        }
    }
    var title: String {
        switch self {
        case .standard: return "默认"; case .remap: return "改键"; case .macro: return "宏"
        case .desktop: return "键鼠"; case .disabled: return "禁用"
        }
    }
}

extension PadProfile {
    func kind(_ id: Int) -> MapKind {
        let t = target(id)
        if desktop?[id] != nil || t == 254 { return .desktop }
        if t == 32 { return .macro }
        if (16...23).contains(t) { return .disabled }
        if t == 255 || t == id { return .standard }
        return .remap
    }
    func mappingSummary(_ id: Int) -> String {
        if let action = desktop?[id] { return action.label }
        switch kind(id) {
        case .standard: return "默认"
        case .remap: return "映射为 \(PadKey.label(target(id)))"
        case .macro: return "宏"
        case .disabled: return "已禁用"
        case .desktop: return "键盘 / 鼠标"
        }
    }
    /// Turbo mode (0 off, 1 hold, 2 toggle) and rate for a plain mapping.
    func turboState(_ id: Int) -> (mode: Int, rate: Int) {
        let o = 13 + id * 3, rate = Int(config[o + 2])
        return (rate == 0 ? 0 : Int(config[o + 1]), rate)
    }
    var changedKeys: Int { PadKey.inputs.filter { kind($0.id) != .standard }.count }
    var macroCount: Int { (try? readMacros().count) ?? 0 }
}

// MARK: - Light bar

enum LightFrames {
    /// Zone indices from the upper-left end of the V to the upper-right end.
    static let order = [3, 4, 0, 1, 2]
    static func colors(_ lighting: Data, time: Double?) -> [Color] {
        guard lighting.count >= 170 else { return Array(repeating: .black, count: 5) }
        let last = min(9, Int(lighting[4]))
        let brightness = Double(min(100, lighting[6])) / 100
        var index = 0, next = 0, blend = 0.0
        if let time, last > 0 {
            let step = max(0.1, Double(lighting[5]) * 0.1)
            let t = time / step
            index = Int(t) % (last + 1); next = (index + 1) % (last + 1); blend = t - floor(t)
        }
        return order.map { zone in
            func channel(_ c: Int) -> Double {
                let a = Double(lighting[20 + 30 * zone + 3 * index + c]), b = Double(lighting[20 + 30 * zone + 3 * next + c])
                return (a * (1 - blend) + b * blend) / 255 * brightness
            }
            return Color(.sRGB, red: channel(0), green: channel(1), blue: channel(2))
        }
    }
    /// Colours of one stored frame at full brightness, in V order.
    static func frame(_ lighting: Data, _ index: Int) -> [Color] {
        order.map { zone in
            let i = 20 + 30 * zone + 3 * index
            return Color(.sRGB, red: Double(lighting[i]) / 255, green: Double(lighting[i + 1]) / 255, blue: Double(lighting[i + 2]) / 255)
        }
    }
}

enum PadPainter {
    static let vBar = [CGPoint(x: 617, y: 104), CGPoint(x: 836, y: 351), CGPoint(x: 1057, y: 104)]
    static let led = CGRect(x: 812, y: 473, width: 48, height: 10)

    static func paint(_ ctx: inout GraphicsContext, size: CGSize, image: NSImage?, layout: ArtLayout,
                      face: PadFace, lighting: Data?, led tint: Color?, time: Double?) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.stage))
        guard let image else { return }
        let frame = layout.imageFrame
        ctx.draw(Image(nsImage: image).interpolation(.high), in: frame)
        fadeEdges(&ctx, frame, layout.scale)
        guard face == .front else { return }
        if let lighting { lightBar(&ctx, layout, LightFrames.colors(lighting, time: time)) }
        if let tint { statusLight(&ctx, layout, tint) }
    }

    private static func fadeEdges(_ ctx: inout GraphicsContext, _ f: CGRect, _ s: CGFloat) {
        let solid = Palette.stage, clear = Palette.stage.opacity(0)
        let side = 200 * s, cap = 50 * s
        func band(_ r: CGRect, _ a: CGPoint, _ b: CGPoint) {
            ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [solid, clear]), startPoint: a, endPoint: b))
        }
        band(CGRect(x: f.minX - 1, y: f.minY, width: side, height: f.height), CGPoint(x: f.minX, y: 0), CGPoint(x: f.minX + side, y: 0))
        band(CGRect(x: f.maxX - side + 1, y: f.minY, width: side, height: f.height), CGPoint(x: f.maxX, y: 0), CGPoint(x: f.maxX - side, y: 0))
        band(CGRect(x: f.minX, y: f.minY - 1, width: f.width, height: cap), CGPoint(x: 0, y: f.minY), CGPoint(x: 0, y: f.minY + cap))
        band(CGRect(x: f.minX, y: f.maxY - cap + 1, width: f.width, height: cap), CGPoint(x: 0, y: f.maxY), CGPoint(x: 0, y: f.maxY - cap))
    }

    private static func lightBar(_ ctx: inout GraphicsContext, _ layout: ArtLayout, _ colors: [Color]) {
        var path = Path()
        path.move(to: layout.point(vBar[0])); path.addLine(to: layout.point(vBar[1])); path.addLine(to: layout.point(vBar[2]))
        let stops = zip(colors, [0.1, 0.3, 0.5, 0.7, 0.9]).map { Gradient.Stop(color: $0.0, location: $0.1) }
        let shade = GraphicsContext.Shading.linearGradient(Gradient(stops: stops),
                                                           startPoint: layout.point(vBar[0]), endPoint: layout.point(vBar[2]))
        let s = layout.scale
        var glow = ctx
        glow.blendMode = .plusLighter
        glow.drawLayer { layer in
            layer.opacity = 0.7
            layer.addFilter(.blur(radius: 24 * s))
            layer.stroke(path, with: shade, style: StrokeStyle(lineWidth: 44 * s, lineCap: .round, lineJoin: .round))
        }
        glow.drawLayer { layer in
            layer.addFilter(.blur(radius: 6 * s))
            layer.stroke(path, with: shade, style: StrokeStyle(lineWidth: 17 * s, lineCap: .round, lineJoin: .round))
        }
        glow.stroke(path, with: shade, style: StrokeStyle(lineWidth: 9 * s, lineCap: .round, lineJoin: .round))
    }

    private static func statusLight(_ ctx: inout GraphicsContext, _ layout: ArtLayout, _ tint: Color) {
        let r = layout.rect(led)
        let slit = Path(roundedRect: r, cornerRadius: r.height / 2)
        var glow = ctx
        glow.blendMode = .plusLighter
        glow.drawLayer { layer in
            layer.opacity = 0.8
            layer.addFilter(.blur(radius: 14 * layout.scale))
            layer.fill(Path(roundedRect: r.insetBy(dx: -8 * layout.scale, dy: -6 * layout.scale), cornerRadius: r.height), with: .color(tint))
        }
        glow.fill(slit, with: .color(tint.opacity(0.95)))
    }
}

extension DeviceMode {
    /// The colour of the controller's status light in this mode.
    var lightTint: Color? {
        switch self {
        case .white, .whiteEditing: return Color(white: 0.95)
        case .blue: return Color(hex: 0x3B7CFF)
        default: return nil
        }
    }
}

/// The controller render with its lights. Purely visual.
struct PadRender: View {
    var face: PadFace = .front
    var lighting: Data?
    var mode: DeviceMode = .missing
    var animate = false
    var inset: CGFloat = 10
    var focus: CGRect = PadArt.content
    var body: some View {
        let image = PadArt.image(face)
        let tint = mode.lightTint
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !animate)) { timeline in
            Canvas { ctx, size in
                let layout = ArtLayout(size: size, inset: inset, focus: focus)
                PadPainter.paint(&ctx, size: size, image: image, layout: layout, face: face, lighting: lighting, led: tint,
                                 time: animate ? timeline.date.timeIntervalSinceReferenceDate : nil)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Interactive stage

struct ControllerStage: View {
    let profile: PadProfile
    @Binding var selected: Int
    var mode: DeviceMode
    @State private var face: PadFace = .front
    @State private var hovered: Int?
    private let inset: CGFloat = 14
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Segmented(options: [(PadFace.front, "正面"), (PadFace.back, "背面")], selection: $face, small: true).fixedSize()
                Text(face == .front ? "点按键位，选择要设置的按键" : "背面按握持方向显示")
                    .font(.system(size: 11.5)).foregroundStyle(Palette.text3).lineLimit(1)
                Spacer(minLength: 8)
                legend
            }
            .padding(.horizontal, 16).padding(.top, 14)
            GeometryReader { geo in
                let layout = ArtLayout(size: geo.size, inset: inset)
                ZStack(alignment: .topLeading) {
                    PadRender(face: face, lighting: profile.lighting, mode: mode, inset: inset)
                        .id(face)
                        .transition(.opacity)
                    ForEach(PadSpot.all.filter { $0.face == face }, id: \.uid) { spot in
                        SpotButton(spot: spot, kind: profile.kind(spot.id), badge: badge(spot.id),
                                   selected: selected == spot.id, hovered: hovered == spot.id, scale: layout.scale) {
                            selected = spot.id
                        }
                        .position(layout.point(spot.center))
                        .onHover { inside in
                            if inside { hovered = spot.id } else if hovered == spot.id { hovered = nil }
                        }
                    }
                    if let hovered, let spot = PadSpot.all.first(where: { $0.id == hovered && $0.face == face }) {
                        tag(for: spot, layout: layout)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .panel(fill: Palette.stage)
        .onAppear { face = PadSpot.face(for: selected, current: .front) ?? .front }
        .onChange(of: selected) { _, new in
            if let next = PadSpot.face(for: new, current: face) { withAnimation(.easeInOut(duration: 0.28)) { face = next } }
        }
        .animation(.easeInOut(duration: 0.28), value: face)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([MapKind.remap, .macro, .desktop, .disabled], id: \.title) { kind in
                HStack(spacing: 5) {
                    Circle().fill(kind.color).frame(width: 6, height: 6)
                    Text(kind.title).font(.system(size: 11)).foregroundStyle(Palette.text3)
                }
            }
        }
    }

    private func badge(_ id: Int) -> SpotBadge? {
        switch profile.kind(id) {
        case .standard: return nil
        case .remap:
            let t = profile.target(id)
            return SpotBadge(color: Palette.remap, text: KeyInfo.glyph(t), symbol: KeyInfo.symbol(t))
        case .macro: return SpotBadge(color: Palette.macro, text: nil, symbol: "waveform")
        case .disabled: return SpotBadge(color: Palette.danger, text: nil, symbol: "nosign")
        case .desktop:
            let mouse = profile.desktop?[id].map { $0.kind != .key } ?? false
            return SpotBadge(color: Palette.desktop, text: nil, symbol: mouse ? "computermouse.fill" : "keyboard.fill")
        }
    }

    private func tag(for spot: PadSpot, layout: ArtLayout) -> some View {
        let p = layout.point(spot.center)
        let half = max(spot.size.width, spot.size.height) * layout.scale / 2
        let below = spot.center.y < 230
        let kind = profile.kind(spot.id)
        return HStack(spacing: 6) {
            Text(KeyInfo.title(spot.id)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.text)
            Text(profile.mappingSummary(spot.id)).font(.system(size: 11.5))
                .foregroundStyle(kind == .standard ? Palette.text2 : kind.color)
        }
        .padding(.horizontal, 9).frame(height: 24)
        .background(Capsule().fill(Color(hex: 0x1A1C22).opacity(0.96)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
        .fixedSize()
        .position(x: p.x, y: p.y + (below ? half + 22 : -half - 22))
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

struct SpotBadge {
    let color: Color
    let text: String?
    let symbol: String?
}

private struct SpotButton: View {
    let spot: PadSpot
    let kind: MapKind
    let badge: SpotBadge?
    let selected: Bool
    let hovered: Bool
    let scale: CGFloat
    let action: () -> Void

    var body: some View {
        let w = spot.size.width * scale + 9, h = spot.size.height * scale + 9
        let shape = outline(w, h)
        Button(action: action) {
            ZStack {
                shape.fill(fill)
                shape.stroke(stroke, lineWidth: selected ? 2.2 : 1.6)
            }
            .frame(width: w, height: h)
            .contentShape(shape)
            .shadow(color: selected ? Palette.accent.opacity(0.9) : .clear, radius: selected ? 9 : 0)
            .rotationEffect(.degrees(spot.angle))
        }
        .buttonStyle(.plain)
        .overlay {
            if let badge { badgeView(badge).offset(badgeOffset(w, h)).allowsHitTesting(false) }
        }
        .animation(.easeOut(duration: 0.14), value: hovered)
        .animation(.easeOut(duration: 0.18), value: selected)
        .accessibilityLabel("选择" + PadKey.label(spot.id))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func outline(_ w: CGFloat, _ h: CGFloat) -> AnyShape {
        switch spot.shape {
        case .circle: return AnyShape(Circle())
        case .pill, .paddle: return AnyShape(Capsule())
        case .rounded: return AnyShape(RoundedRectangle(cornerRadius: min(w, h) * 0.32, style: .continuous))
        }
    }
    private var fill: Color {
        if selected { return Palette.accent.opacity(0.2) }
        if hovered { return Color.white.opacity(0.1) }
        if kind != .standard { return kind.color.opacity(0.12) }
        return Color.white.opacity(0.001)
    }
    private var stroke: Color {
        if selected { return Palette.accentHi }
        if hovered { return Color.white.opacity(0.7) }
        if kind != .standard { return kind.color.opacity(0.9) }
        return .clear
    }
    private func badgeOffset(_ w: CGFloat, _ h: CGFloat) -> CGSize {
        switch spot.shape {
        case .circle: return CGSize(width: w * 0.36, height: -h * 0.36)
        case .rounded: return CGSize(width: w * 0.42, height: -h * 0.42)
        case .pill: return CGSize(width: w / 2 - h * 0.25, height: -h / 2)
        case .paddle:
            let a = spot.angle * .pi / 180, x = w / 2 + 2, y = -h / 2 + 16
            return CGSize(width: x * cos(a) - y * sin(a), height: x * sin(a) + y * cos(a))
        }
    }
    private func badgeView(_ b: SpotBadge) -> some View {
        Group {
            if let symbol = b.symbol {
                Image(systemName: symbol).font(.system(size: 8.5, weight: .bold))
            } else {
                Text(b.text ?? "").font(.system(size: 9.5, weight: .heavy, design: .rounded))
            }
        }
        .foregroundStyle(Color.black.opacity(0.82))
        .padding(.horizontal, 4)
        .frame(minWidth: 18, minHeight: 18)
        .background(Capsule().fill(b.color))
        .overlay(Capsule().strokeBorder(Color.black.opacity(0.3), lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
        .fixedSize()
    }
}
