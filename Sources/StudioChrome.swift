import SwiftUI
import AppKit

struct StudioSection: Identifiable {
    let id: String, title: String, icon: String, subtitle: String
    static let all = [
        Self(id: "按键", title: "按键映射", icon: "dpad", subtitle: "点按手柄上的键位，再选它要执行的功能。"),
        Self(id: "宏", title: "宏管理", icon: "waveform.path.ecg", subtitle: "录制一段手柄操作，按下触发键时自动执行。"),
        Self(id: "摇杆", title: "摇杆", icon: "scope", subtitle: "调整响应曲线、死区和摇杆范围。"),
        Self(id: "扳机", title: "扳机", icon: "dial.medium", subtitle: "设定扳机从哪里开始响应、到哪里算按满。"),
        Self(id: "体感", title: "体感", icon: "gyroscope", subtitle: "把陀螺仪映射成摇杆或鼠标。"),
        Self(id: "振动", title: "振动", icon: "waveform", subtitle: "开关握把振动，分别调整左右马达。"),
        Self(id: "灯效", title: "灯光", icon: "light.max", subtitle: "选择灯效模式，或者逐帧编辑五区灯带。"),
    ]
    static func named(_ id: String) -> Self { all.first { $0.id == id } ?? all[0] }
}

private let presetLetters = ["A", "B", "X", "Y"]
let studioVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2"

// MARK: - Sidebar

struct Sidebar: View {
    @ObservedObject var model: StudioModel
    let library: () -> Void
    let help: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WindowDragArea().frame(height: 38)
            DeviceCard(model: model, help: help).padding(.horizontal, 12)
            SectionLabel("设置").padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 6)
            VStack(spacing: 2) {
                ForEach(StudioSection.all) { section in
                    NavRow(icon: section.icon, title: section.title, on: model.screen == section.id) {
                        badge(for: section.id)
                    } action: { model.screen = section.id }
                }
            }
            .padding(.horizontal, 10)
            .disabled(model.draft == nil)
            Spacer(minLength: 16)
            VStack(spacing: 2) {
                NavRow(icon: "archivebox", title: "配置库与备份", on: false, badge: { EmptyView() }, action: library)
                NavRow(icon: "questionmark.circle", title: "连接说明", on: false, badge: { EmptyView() }, action: help)
            }
            .padding(.horizontal, 10)
            Text("黑武士配置台 \(studioVersion)")
                .font(.system(size: 10.5)).foregroundStyle(Palette.text3)
                .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 12)
        }
        .frame(width: 236)
        .frame(maxHeight: .infinity)
        .background(Palette.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Palette.line).frame(width: 1) }
    }

    @ViewBuilder private func badge(for id: String) -> some View {
        if let p = model.draft?.image {
            switch id {
            case "按键":
                let n = p.changedKeys
                if n > 0 { CountBadge(text: "\(n)") }
            case "宏":
                let n = p.macroCount
                if n > 0 { CountBadge(text: "\(n)/5") }
            case "体感":
                if p.config[137] != 0 { Text(["关", "左摇杆", "右摇杆", "鼠标"][min(3, Int(p.config[137]))]).badgeText() }
            case "振动":
                if p.config[145] != 0 { Text("关").badgeText() }
            case "灯效":
                if p.lighting[8] == 6 { Text("关").badgeText() } else {
                    Capsule()
                        .fill(LinearGradient(colors: LightFrames.frame(p.lighting, 0), startPoint: .leading, endPoint: .trailing))
                        .frame(width: 22, height: 8)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
                }
            default: EmptyView()
            }
        }
    }
}

private extension Text {
    func badgeText() -> some View { font(.system(size: 11)).foregroundStyle(Palette.text3) }
}

private struct CountBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(Palette.text2)
            .padding(.horizontal, 6).frame(height: 17)
            .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

private struct NavRow<Badge: View>: View {
    let icon: String
    let title: String
    let on: Bool
    @ViewBuilder var badge: () -> Badge
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(on ? Palette.accentHi : Palette.text2)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 13, weight: on ? .semibold : .medium))
                    .foregroundStyle(on ? Palette.text : Palette.text2)
                Spacer(minLength: 4)
                badge()
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(on ? Color.white.opacity(0.075) : Color.white.opacity(hovering && enabled ? 0.035 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
    }
}

private struct DeviceCard: View {
    @ObservedObject var model: StudioModel
    let help: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PadRender(face: .front, lighting: model.draft?.image.lighting, mode: model.mode, inset: 4)
                .frame(height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text("黑武士 4 Pro").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Palette.text)
                HStack(spacing: 6) {
                    StatusDot(color: statusColor, glow: model.mode.configurable || model.mode == .white)
                    Text(model.mode.label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.text2)
                }
                if !model.firmware.isEmpty {
                    Text("固件 \(model.firmware)").font(.system(size: 10.5)).foregroundStyle(Palette.text3)
                }
            }
            .padding(.horizontal, 4).padding(.top, 10)
            action.padding(.top, 12)
        }
        .padding(10)
        .panel(radius: 14)
    }

    private var statusColor: Color {
        switch model.mode {
        case .blue: return Color(hex: 0x4C8DFF)
        case .whiteEditing: return Palette.live
        case .white: return Color(white: 0.9)
        case .multiple: return Palette.macro
        case .missing: return Palette.text3
        }
    }

    @ViewBuilder private var action: some View {
        switch model.mode {
        case .white:
            Button(action: model.connectWhite) { Label("连接手柄", systemImage: "link") }
                .buttonStyle(StudioButtonStyle(kind: .primary, small: true, wide: true))
                .disabled(model.busy || model.recording)
        case .whiteEditing:
            Button(action: model.releaseWhite) { Label("返回游戏", systemImage: "gamecontroller") }
                .buttonStyle(StudioButtonStyle(kind: .secondary, small: true, wide: true))
                .disabled(model.hasWork || model.recording)
        case .blue:
            Button { model.readBoard() } label: { Label("读取手柄", systemImage: "arrow.down.to.line") }
                .buttonStyle(StudioButtonStyle(kind: .secondary, small: true, wide: true))
                .disabled(!model.boardAvailable)
        case .missing, .multiple:
            Button(action: help) { Label("如何连接", systemImage: "questionmark.circle") }
                .buttonStyle(StudioButtonStyle(kind: .secondary, small: true, wide: true))
        }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @ObservedObject var model: StudioModel
    @State private var width: CGFloat = 1000
    var body: some View {
        let compact = width < 900
        HStack(spacing: 10) {
            PresetTabs(model: model, compact: compact)
            Spacer(minLength: 10)
            syncControl(compact)
            IconButton(symbol: "arrow.down.to.line", help: "从手柄读取四个预设") { model.readBoard() }
                .disabled(!model.boardAvailable)
            Button { model.prepareWrite() } label: { Label(compact ? "写入" : "写入手柄", systemImage: "arrow.up.to.line") }
                .buttonStyle(StudioButtonStyle(kind: model.draft?.dirty == true ? .primary : .secondary))
                .disabled(!model.boardAvailable || model.draft == nil)
                .help("预览、备份并写入当前板载位置")
            moreMenu
        }
        .padding(.horizontal, 18)
        .frame(height: 60)
        .background {
            ZStack {
                WindowDragArea()
                GeometryReader { geo in
                    Color.clear
                        .onAppear { width = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in width = w }
                }
            }
        }
        .overlay(alignment: .bottom) { RowDivider() }
    }

    @ViewBuilder private func syncControl(_ compact: Bool) -> some View {
        if model.mode.configurable {
            HStack(spacing: 8) {
                StatusDot(color: model.liveEditing ? Palette.live : Palette.text3, size: 6, glow: model.liveEditing)
                if !compact {
                    Text("实时同步").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.text2)
                }
                Toggle("实时同步", isOn: $model.liveEditing)
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    .onChange(of: model.liveEditing) { _, on in if !on { model.suspendLive() } }
            }
            .padding(.leading, 12).padding(.trailing, 8)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
            .help("开启后，改动会立即同步到手柄当前预设")
        } else {
            HStack(spacing: 7) {
                if !compact { Image(systemName: "internaldrive").font(.system(size: 11.5, weight: .medium)) }
                Text(compact ? "离线" : "离线编辑").font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 12).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
            .help("改动保存在这台 Mac 上，连接手柄后再写入")
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("打开备份…") { model.chooseFile() }
            Button("导出当前预设…") { model.export(onlySelected: true) }.disabled(model.draft == nil)
            Button("导出全部工作副本…") { model.export() }.disabled(model.state.slots.isEmpty)
            Menu("复制当前预设到") {
                ForEach((1...4).filter { $0 != model.selected }, id: \.self) { n in
                    Button("\(n) 号 · \(model.state.slots[n]?.image.name ?? "预设")") { model.copySelected(to: n) }
                }
            }
            .disabled(model.draft == nil)
            Divider()
            Button("采用最近读回的手柄版本") { model.adoptHardware() }
                .disabled(model.draft?.baseline == nil || model.draft?.dirty != true)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.text2)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多")
        .disabled(model.busy || model.recording)
    }
}

struct PresetTabs: View {
    @ObservedObject var model: StudioModel
    var compact = false
    @Namespace private var space
    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...4, id: \.self) { n in tab(n) }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.28)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.line))
        .disabled(model.busy || model.recording)
    }

    private func tab(_ n: Int) -> some View {
        let on = model.selected == n
        let slot = model.state.slots[n]
        return Button {
            withAnimation(.snappy(duration: 0.22)) { model.select(n) }
        } label: {
            HStack(spacing: compact ? 6 : 8) {
                Text("\(n)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(on ? Color.white : Palette.text2)
                    .frame(width: 19, height: 19)
                    .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(on ? AnyShapeStyle(Palette.accent.gradient) : AnyShapeStyle(Color.white.opacity(0.08))))
                    .overlay(alignment: .topTrailing) {
                        if slot?.dirty == true {
                            Circle().fill(Palette.macro).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Palette.canvas, lineWidth: 1.5))
                                .offset(x: 3, y: -3)
                                .help("有未写入手柄的改动")
                        }
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(slot?.image.name ?? "预设 \(n)")
                        .font(.system(size: 12.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(slot == nil ? Palette.text3 : (on ? Palette.text : Palette.text2))
                        .lineLimit(1)
                    if !compact {
                        Text(slot == nil ? "未读取" : "SELECT＋\(presetLetters[n - 1])")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.text3)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.leading, compact ? 6 : 8).padding(.trailing, compact ? 8 : 11)
            .frame(height: compact ? 34 : 40)
            .frame(maxWidth: 168, alignment: .leading)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.control)
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "preset", in: space)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(n) 号 \(slot?.image.name ?? "预设")")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        HStack(spacing: 8) {
            if model.busy {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(tint)
            }
            Text(text).font(.system(size: 11.5)).foregroundStyle(Palette.text2).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if let p = model.progress {
                ProgressView(value: p).progressViewStyle(.linear).tint(Palette.accent).frame(width: 150)
                Text("\(Int(p * 100))%").font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.text3)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 30)
        .background(Palette.sidebar)
        .overlay(alignment: .top) { RowDivider() }
    }
    private var icon: String {
        if model.state.pending != nil { return "clock.arrow.circlepath" }
        return model.mode.configurable ? "checkmark.circle" : "internaldrive"
    }
    private var tint: Color {
        if model.state.pending != nil { return Palette.macro }
        return model.mode.configurable ? Palette.live : Palette.text3
    }
    private var text: String {
        if let pending = model.state.pending { return "\(pending.slot) 号预设写入待核对 · 重新读取可验证" }
        if !model.message.isEmpty { return model.message }
        return model.mode.configurable ? "已连接，编辑当前板载预设。" : "离线工作副本"
    }
}

// MARK: - Page header

struct PageHeader: View {
    @ObservedObject var model: StudioModel
    let draft: SlotDraft
    var body: some View {
        let section = StudioSection.named(model.screen)
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
                Text(section.subtitle).font(.system(size: 12.5)).foregroundStyle(Palette.text3)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Text("\(model.selected) 号").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.text3)
                Text(draft.image.name.isEmpty ? "未命名" : draft.image.name)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                RenameButton(model: model, name: draft.image.name)
                syncChip
            }
        }
    }
    @ViewBuilder private var syncChip: some View {
        if model.state.pending?.slot == model.selected {
            Chip(text: "待核对", tint: Palette.macro)
        } else if draft.dirty {
            Chip(text: "未写入手柄", tint: Palette.macro)
        } else if draft.baseline != nil {
            Chip(text: "与手柄一致", tint: Palette.live)
        } else {
            Chip(text: draft.origin)
        }
    }
}
