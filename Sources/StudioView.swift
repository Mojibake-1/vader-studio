import SwiftUI
import AppKit

private let shortcuts = ["A", "B", "X", "Y"]

struct StudioView: View {
    @ObservedObject var model: StudioModel
    @State private var key: Int
    @State private var editor: MacroDraft?
    @State private var library = false
    @State private var help = false
    init(model: StudioModel, initialKey: Int = 19) {
        self.model = model
        _key = State(initialValue: initialKey)
    }
    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model, library: { library = true }, help: { help = true })
                .disabled(model.recording || (model.busy && !model.applyingLive))
            VStack(spacing: 0) {
                TopBar(model: model)
                if let d = model.draft {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            PageHeader(model: model, draft: d)
                            page(d)
                        }
                        .padding(.horizontal, 26).padding(.top, 22).padding(.bottom, 30)
                        .frame(maxWidth: 1240, alignment: .topLeading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .scrollIndicators(.automatic)
                    .disabled(model.busy && !model.applyingLive)
                } else {
                    EmptyState(model: model, help: { help = true })
                }
                StatusBar(model: model)
            }
            .background(Palette.canvas)
        }
        .ignoresSafeArea()
        .background(Palette.canvas)
        .preferredColorScheme(.dark)
        .tint(Palette.accent)
        .sheet(item: $editor) { MacroEditor($0, model: model).sheetChrome() }
        .sheet(isPresented: $library) { LibraryView(model: model).sheetChrome() }
        .sheet(isPresented: $help) { HelpView(firmware: model.firmware).sheetChrome() }
        .sheet(item: $model.opening) { OpenChoiceSheet(item: $0, model: model).sheetChrome() }
        .sheet(item: $model.preview) { WritePreviewSheet(plan: $0, model: model).sheetChrome() }
        .alert("配置提示", isPresented: Binding(get: { model.fault != nil }, set: { if !$0 { model.fault = nil } })) {
            Button("好") { model.fault = nil }
        } message: { Text(model.fault ?? "") }
    }

    @ViewBuilder private func page(_ d: SlotDraft) -> some View {
        switch model.screen {
        case "按键": KeyPage(model: model, profile: d.image, key: $key, editor: $editor)
        case "宏": MacroPage(model: model, profile: d.image, editor: $editor)
        default: TuningPage(model: model, profile: d.image, page: model.screen)
        }
    }
}

extension View {
    func sheetChrome() -> some View {
        background(Palette.panel).preferredColorScheme(.dark).tint(Palette.accent)
    }
}

// MARK: - Empty state

private struct EmptyState: View {
    @ObservedObject var model: StudioModel
    let help: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            PadRender(face: .front, mode: model.mode, inset: 0)
                .frame(maxWidth: 560, maxHeight: 330)
                .padding(.horizontal, 40)
            VStack(spacing: 8) {
                Text("打开黑武士预设").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
                Text("读取手柄上的四个板载预设，或者打开之前导出的配置。")
                    .font(.system(size: 13)).foregroundStyle(Palette.text2)
            }
            .padding(.top, 8)
            HStack(spacing: 10) {
                if model.mode == .white {
                    Button(action: model.connectWhite) { Label("连接手柄", systemImage: "link") }
                        .buttonStyle(StudioButtonStyle(kind: .primary))
                        .disabled(model.busy || model.recording)
                } else {
                    Button { model.readBoard() } label: { Label("读取手柄", systemImage: "arrow.down.to.line") }
                        .buttonStyle(StudioButtonStyle(kind: .primary))
                        .disabled(!model.boardAvailable)
                }
                Button { model.chooseFile() } label: { Label("打开备份…", systemImage: "folder") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary))
                Button(action: help) { Label("连接说明", systemImage: "questionmark.circle") }
                    .buttonStyle(StudioButtonStyle(kind: .ghost))
            }
            .padding(.top, 20)
            Spacer(minLength: 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.stage)
    }
}

// MARK: - Rename

struct RenameButton: View {
    @ObservedObject var model: StudioModel
    let name: String
    @State private var show = false
    @State private var text = ""
    var body: some View {
        Button { text = name; show = true } label: {
            Image(systemName: "pencil")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("重命名预设")
        .disabled(model.busy)
        .popover(isPresented: $show, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("预设名称").font(.system(size: 13, weight: .semibold))
                TextField("名称", text: $text).textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                HStack {
                    Text("\(text.utf16.count) / 8").font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(text.utf16.count > 8 ? Palette.danger : Palette.text3)
                    Spacer()
                    Button("保存", action: save)
                        .buttonStyle(StudioButtonStyle(kind: .primary, small: true))
                        .disabled(text.isEmpty || text.utf16.count > 8)
                }
            }
            .padding(16).frame(width: 240)
        }
    }
    private func save() {
        guard !text.isEmpty, text.utf16.count <= 8 else { return }
        model.edit { try $0.rename(text) }
        show = false
    }
}

// MARK: - Key mapping page

struct KeyPage: View {
    @ObservedObject var model: StudioModel
    let profile: PadProfile
    @Binding var key: Int
    @Binding var editor: MacroDraft?
    @State private var group = 0
    @State private var listening: CaptureFlag?
    @State private var editingDesktop = false
    private let groups = ["背键与扩展键", "面键与方向", "肩键与系统"]
    private let faceKeys = [0, 1, 2, 3, 4, 5, 7, 8]

    private var keys: [PadKey] {
        if group == 0 { return PadKey.extra }
        return PadKey.output.filter { $0.id != 27 && (group == 1 ? faceKeys.contains($0.id) : !faceKeys.contains($0.id)) }
    }
    private func groupOf(_ id: Int) -> Int {
        if PadKey.extra.contains(where: { $0.id == id }) { return 0 }
        return faceKeys.contains(id) ? 1 : 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    ControllerStage(profile: profile, selected: $key, mode: model.mode)
                        .frame(minWidth: 440, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
                    inspector.frame(width: 304)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 16) {
                    ControllerStage(profile: profile, selected: $key, mode: model.mode)
                        .frame(height: 360)
                    HStack(alignment: .top, spacing: 12) {
                        targetCard
                        VStack(spacing: 12) {
                            turboCard
                            actionsCard
                        }
                    }
                }
            }
            keyList
            if let map = profile.desktop, !map.isEmpty {
                DesktopActivation(session: model.desktopSession, mode: model.mode, slot: model.selected, map: map)
            }
        }
        .onAppear { group = groupOf(key) }
        .onDisappear { listening?.stop() }
        .onChange(of: key) { _, new in
            let g = groupOf(new)
            if g != group { withAnimation(.snappy(duration: 0.22)) { group = g } }
        }
        .sheet(isPresented: $editingDesktop) {
            DesktopEditor(model: model, input: key, action: profile.desktop?[key] ?? DesktopAction()).sheetChrome()
        }
    }

    // MARK: Inspector

    private var inspector: some View {
        VStack(spacing: 12) {
            targetCard
            turboCard
            actionsCard
        }
    }

    private var targetCard: some View {
        let kind = profile.kind(key)
        let target = profile.target(key)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                KeyCap(text: KeyInfo.glyph(key), symbol: KeyInfo.symbol(key), size: 42, selected: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(KeyInfo.title(key)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.text)
                    Text(KeyInfo.detail(key)).font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                }
                Spacer(minLength: 6)
                Chip(text: kind.title, tint: kind == .standard ? Palette.text2 : kind.color)
            }
            RowDivider()
            HStack {
                SectionLabel("映射到")
                Spacer()
                Text(profile.mappingSummary(key)).font(.system(size: 11.5))
                    .foregroundStyle(kind == .standard ? Palette.text3 : kind.color).lineLimit(1)
            }
            TargetPalette(current: target) { t in model.edit { try $0.mapKey(key, to: t) } }
                .disabled(model.busy && !model.applyingLive)
            Button {
                if let listening { listening.stop() } else { captureTarget() }
            } label: {
                Label(listening == nil ? "按手柄选键" : "取消监听", systemImage: listening == nil ? "hand.tap" : "xmark")
            }
            .buttonStyle(StudioButtonStyle(kind: listening == nil ? .secondary : .destructive, small: true, wide: true))
            .disabled(!model.mode.canRecord || (model.busy && listening == nil))
            .help("按一下手柄上的键，把它设为映射目标")
            if listening != nil {
                HStack(spacing: 7) {
                    StatusDot(color: Palette.accent, glow: true)
                    Text("正在监听，按一下目标手柄键。").font(.system(size: 11.5)).foregroundStyle(Palette.accentHi)
                }
            }
        }
        .card(padding: 16)
    }

    @ViewBuilder private var turboCard: some View {
        let kind = profile.kind(key)
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "连发", icon: "bolt.fill", tint: Palette.macro)
            if kind == .macro || kind == .desktop {
                Text("宏和 Mac 键鼠动作不能设置连发。").font(.system(size: 11.5)).foregroundStyle(Palette.text3)
            } else {
                let state = profile.turboState(key)
                Segmented(options: [(0, "关闭"), (1, "按住连发"), (2, "点击切换")],
                          selection: Binding(get: { state.mode }, set: { m in
                              model.edit { try $0.turbo(key, mode: m, rate: max(1, min(30, state.rate == 0 ? 10 : state.rate))) }
                          }), fill: true, small: true)
                if state.mode != 0 {
                    SliderRow(title: "频率", value: max(1, state.rate), range: 1...30, labelWidth: 44,
                              display: { "\($0) 次/秒" }) { r in model.edit { try $0.turbo(key, mode: state.mode, rate: r) } }
                }
            }
        }
        .card(padding: 16)
    }

    private var actionsCard: some View {
        let macro = (try? profile.readMacros())?.first { $0.trigger == key }
        return VStack(alignment: .leading, spacing: 0) {
            ActionRow(icon: "waveform", tint: Palette.macro, title: "宏",
                      detail: macro.map { "\(PadMacro.modes[$0.mode] ?? "模式 \($0.mode)") · \($0.steps.count) 个动作" } ?? "按下这个键时自动执行一段操作",
                      button: macro == nil ? "设置" : "编辑") {
                editor = MacroDraft(original: macro?.trigger, value: macro ?? PadMacro(trigger: key, mode: 1, interval: 30, steps: []))
            }
            if key < 24 {
                RowDivider().padding(.vertical, 2)
                ActionRow(icon: "keyboard", tint: Palette.desktop, title: "Mac 键鼠动作",
                          detail: profile.desktop?[key]?.label ?? "在 Mac 上模拟键盘或鼠标",
                          button: profile.desktop?[key] == nil ? "设置" : "修改") { editingDesktop = true }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    // MARK: Key list

    private var keyList: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "全部按键", subtitle: profile.changedKeys == 0 ? "所有按键都是默认功能" : "已改动 \(profile.changedKeys) 个按键",
                       icon: "square.grid.2x2") {
                Segmented(options: groups.enumerated().map { ($0.offset, $0.element) }, selection: $group, small: true)
                    .fixedSize()
                    .onChange(of: group) { _, _ in
                        if !keys.contains(where: { $0.id == key }) { key = keys.first?.id ?? 19 }
                    }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 8)], spacing: 8) {
                ForEach(keys) { item in
                    KeyTile(id: item.id, profile: profile, selected: key == item.id) { key = item.id }
                }
            }
        }
        .card(padding: 18)
    }

    private func captureTarget() {
        let flag = CaptureFlag(), from = key
        listening = flag; model.recording = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try ButtonRecorder.listen(flag) { _, id, down in
                    if down && PadKey.output.contains(where: { $0.id == id }) && flag.active {
                        flag.stop(); DispatchQueue.main.async { model.edit { try $0.mapKey(from, to: id) } }
                    }
                }
            } catch { DispatchQueue.main.async { model.fault = error.localizedDescription } }
            DispatchQueue.main.async { listening = nil; model.recording = false }
        }
    }
}

/// The grid of mapping targets: every controller output, the default and "disabled".
private struct TargetPalette: View {
    let current: Int
    let choose: (Int) -> Void
    private let rows: [[Int]] = [[0, 1, 2, 3], [4, 5, 7, 8], [10, 11, 12, 13], [14, 15, 6, 9]]
    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { id in
                        cell(id, on: current == id) {
                            if let symbol = KeyInfo.symbol(id) {
                                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                            } else {
                                Text(KeyInfo.glyph(id)).font(.system(size: 12.5, weight: .bold, design: .rounded))
                            }
                        }
                    }
                }
            }
            GridRow {
                cell(255, on: current == 255) {
                    Label("默认", systemImage: "arrow.uturn.backward").labelStyle(TightLabelStyle()).font(.system(size: 12, weight: .semibold))
                }
                .gridCellColumns(2)
                cell(27, on: current == 27) { Image(systemName: "house.fill").font(.system(size: 11, weight: .bold)) }
                cell(18, on: (16...23).contains(current), tint: Palette.danger) {
                    Image(systemName: "nosign").font(.system(size: 11.5, weight: .bold))
                }
            }
        }
    }

    private func cell<Content: View>(_ id: Int, on: Bool, tint: Color = Palette.accent, @ViewBuilder content: () -> Content) -> some View {
        Button { choose(id) } label: {
            content()
                .foregroundStyle(on ? Color.white : Palette.text)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.white.opacity(0.055))))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(on ? Color.white.opacity(0.25) : Color.white.opacity(0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(id == 255 ? "恢复默认功能" : id == 18 ? "禁用这个按键" : "映射为 \(PadKey.label(id))")
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct ActionRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String
    let button: String
    let action: () -> Void
    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
                Text(detail).font(.system(size: 11)).foregroundStyle(Palette.text3).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button(button, action: action).buttonStyle(StudioButtonStyle(kind: .secondary, small: true))
        }
        .padding(.vertical, 8)
    }
}

private struct KeyTile: View {
    let id: Int
    let profile: PadProfile
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        let kind = profile.kind(id)
        let turbo = profile.turboState(id).mode != 0 && kind != .macro && kind != .desktop
        Button(action: action) {
            HStack(spacing: 10) {
                KeyCap(text: KeyInfo.glyph(id), symbol: KeyInfo.symbol(id), size: 30,
                       tint: kind == .standard ? nil : kind.color, selected: selected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(KeyInfo.title(id)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1)
                    Text(profile.mappingSummary(id)).font(.system(size: 11))
                        .foregroundStyle(kind == .standard ? Palette.text3 : kind.color).lineLimit(1)
                }
                Spacer(minLength: 2)
                if turbo {
                    Image(systemName: "bolt.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.macro).help("已开启连发")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Palette.accent.opacity(0.13) : Color.white.opacity(hovering ? 0.05 : 0.028)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Palette.accent.opacity(0.7) : Palette.line, lineWidth: selected ? 1.2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct DesktopActivation: View {
    @ObservedObject var session: DesktopSession
    let mode: DeviceMode, slot: Int, map: [Int: DesktopAction]
    var body: some View {
        CardHeader(title: "Mac 键鼠映射",
                   subtitle: session.notice.isEmpty ? "白灯模式下用 SELECT＋\(shortcuts[slot - 1]) 选中这个预设。其他应用在前台时生效。" : session.notice,
                   icon: "keyboard", tint: Palette.desktop) {
            Toggle("启用此预设的 Mac 键鼠映射", isOn: Binding(get: { session.active }, set: { on in if on { session.start(map) } else { session.stop() } }))
                .toggleStyle(.switch).labelsHidden()
                .disabled(mode != .white && !session.active)
        }
        .card(padding: 18)
    }
}

// MARK: - Sheets

struct SheetHeader: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Palette.accent
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint == Palette.accent ? Palette.accentHi : tint)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.15)))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.text)
                if let subtitle {
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct Banner: View {
    let text: String
    var icon = "exclamationmark.triangle.fill"
    var tint: Color = Palette.macro
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).padding(.top, 1)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.25)))
    }
}

struct WritePreviewSheet: View {
    let plan: WritePreview
    @ObservedObject var model: StudioModel
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SheetHeader(icon: "arrow.up.to.line", title: "写入 \(plan.slot) 号板载预设",
                        subtitle: "写入前会保存完整原预设，完成后再从手柄读回核对。")
            HStack(spacing: 10) {
                side("手柄上现在", plan.before)
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.text3)
                side("写入之后", plan.after, highlight: true)
            }
            VStack(spacing: 0) {
                row("按键与宏", "\(plan.before.macroCount) → \(plan.after.macroCount) 个宏，\(plan.after.changedKeys) 个改动按键")
                RowDivider()
                row("五区灯带", plan.before.lighting != plan.after.lighting ? "会应用新的灯效设置" : "不变")
            }
            .padding(.horizontal, 14)
            .panel(radius: 10, fill: Palette.raised)
            if plan.externalChange {
                Banner(text: "手柄上的配置自上次读取后有变化。这次写入会用当前草稿替换它。")
            }
            HStack(spacing: 10) {
                Spacer()
                Button("取消") { model.preview = nil }
                    .buttonStyle(StudioButtonStyle(kind: .secondary)).keyboardShortcut(.cancelAction)
                Button("备份并写入") { model.confirm(plan) }
                    .buttonStyle(StudioButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 480)
    }
    private func side(_ title: String, _ p: PadProfile, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 11)).foregroundStyle(Palette.text3)
            Text(p.name.isEmpty ? "未命名" : p.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1)
            Capsule()
                .fill(LinearGradient(colors: LightFrames.frame(p.lighting, 0), startPoint: .leading, endPoint: .trailing))
                .frame(height: 6)
                .opacity(p.lighting[8] == 6 ? 0.25 : 1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 10, fill: highlight ? Palette.accent.opacity(0.1) : Palette.raised)
    }
    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 12.5)).foregroundStyle(Palette.text2)
            Spacer()
            Text(value).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.text)
        }
        .padding(.vertical, 10)
    }
}

struct OpenChoiceSheet: View {
    let item: OpenBackup
    @ObservedObject var model: StudioModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(icon: "doc.zipper", title: "选择要打开的版本",
                        subtitle: "这份 ZIP 同时保存了改键前的预设和《丝之歌》3 号配置。")
            VStack(spacing: 8) {
                ForEach(item.choices) { choice in
                    Button { model.use(choice) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.stack.3d.up").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.accentHi)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(choice.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Palette.text)
                                Text(choice.slots.keys.sorted().map { "\($0) 号 \(choice.slots[$0]?.name ?? "")" }.joined(separator: "  ·  "))
                                    .font(.system(size: 11.5)).foregroundStyle(Palette.text3).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.text3)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .panel(radius: 10, fill: Palette.raised)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            HStack {
                Spacer()
                Button("取消") { model.opening = nil }
                    .buttonStyle(StudioButtonStyle(kind: .secondary)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(24).frame(width: 480)
    }
}

struct LibraryView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var model: StudioModel
    @State private var files: [URL] = []
    private func refresh() {
        if let dir = try? WorkspaceFile.library() {
            files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension == "v4backup" }.sorted { $0.fileDate > $1.fileDate }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                SheetHeader(icon: "archivebox", title: "配置库与备份",
                            subtitle: "保存的草稿、手柄备份和每次写入前的副本都在这里。")
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(StudioButtonStyle(kind: .secondary, small: true)).keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                Button { dismiss(); model.backupHardware() } label: { Label("备份手柄全部预设", systemImage: "externaldrive.badge.plus") }
                    .buttonStyle(StudioButtonStyle(kind: .primary, small: true)).disabled(!model.boardAvailable)
                Button {
                    if let d = model.draft {
                        do { _ = try WorkspaceFile.backup([model.selected: d.image], prefix: "草稿-位置\(model.selected)"); refresh() }
                        catch { model.fault = error.localizedDescription }
                    }
                } label: { Label("保存当前草稿", systemImage: "square.and.arrow.down") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary, small: true)).disabled(model.draft == nil)
                Button { dismiss(); DispatchQueue.main.async { model.chooseFile() } } label: { Label("打开文件…", systemImage: "folder") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary, small: true))
            }
            Group {
                if files.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "archivebox").font(.system(size: 26, weight: .light)).foregroundStyle(Palette.text3)
                        Text("配置库还是空的").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text2)
                        Text("备份手柄或保存草稿后，文件会出现在这里。").font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(files.enumerated()), id: \.element) { index, url in
                                if index > 0 { RowDivider() }
                                HStack(spacing: 12) {
                                    Image(systemName: "doc.text").font(.system(size: 13)).foregroundStyle(Palette.text3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(Palette.text).lineLimit(1).truncationMode(.middle)
                                        Text(url.fileDate.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 11)).foregroundStyle(Palette.text3)
                                    }
                                    Spacer()
                                    Button("打开") { dismiss(); DispatchQueue.main.async { model.openFile(url) } }
                                        .buttonStyle(StudioButtonStyle(kind: .secondary, small: true))
                                }
                                .padding(.horizontal, 14).padding(.vertical, 9)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .panel(radius: 10, fill: Palette.raised)
            HStack {
                Text("\(files.count) 个文件").font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                Spacer()
                Button { if let dir = try? WorkspaceFile.library() { NSWorkspace.shared.open(dir) } } label: {
                    Label("在访达中显示", systemImage: "folder")
                }
                .buttonStyle(StudioButtonStyle(kind: .ghost, small: true))
            }
        }
        .padding(24).frame(width: 620, height: 460)
        .onAppear { refresh() }
    }
}
extension URL { var fileDate: Date { (try? resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast } }

struct HelpView: View {
    @Environment(\.dismiss) var dismiss
    let firmware: String
    private let steps: [(String, String, Color)] = [
        ("cable.connector", "用 USB 线或 2.4 GHz 接收器连接，手柄背面切到 PC 档。", Palette.text2),
        ("link", "白灯时点「连接手柄」，在 macOS 授权窗口里允许访问。配置完点「返回游戏」。", Palette.text2),
        ("circle.fill", "也可以长按 FN＋A 切到蓝灯，直接读写预设。", Color(hex: 0x4C8DFF)),
        ("gamecontroller", "游戏时长按 FN＋X 切回白灯。", Palette.text2),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SheetHeader(icon: "gamecontroller", title: "连接黑武士 4 Pro", subtitle: "两种连接方式都能读写板载预设。")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 { RowDivider().padding(.leading, 36) }
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.text2)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.07)))
                        Text(step.1).font(.system(size: 13)).foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
                        Spacer(minLength: 4)
                        Image(systemName: step.0).font(.system(size: 12, weight: .medium)).foregroundStyle(step.2).padding(.top, 5)
                    }
                    .padding(.vertical, 11)
                }
            }
            .padding(.horizontal, 14)
            .panel(radius: 10, fill: Palette.raised)
            HStack(spacing: 6) {
                KeyCap(text: "SEL", symbol: "rectangle.on.rectangle", size: 22)
                Text("＋").foregroundStyle(Palette.text3)
                ForEach(shortcuts, id: \.self) { KeyCap(text: $0, size: 22) }
                Text("选 1 至 4 号板载预设").font(.system(size: 12)).foregroundStyle(Palette.text2).padding(.leading, 4)
            }
            HStack {
                if !firmware.isEmpty { Text("读到的手柄固件　\(firmware)").font(.system(size: 11.5)).foregroundStyle(Palette.text3) }
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(StudioButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 480)
    }
}

struct DesktopEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StudioModel
    let input: Int
    @State var action: DesktopAction
    private var keyOptions: [(Int, String)] {
        DesktopAction.keys.keys.sorted { DesktopAction.keys[$0]!.localizedStandardCompare(DesktopAction.keys[$1]!) == .orderedAscending }
            .map { ($0, DesktopAction.keys[$0]!) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(icon: "keyboard", title: "Mac 键盘与鼠标", subtitle: "按下\(KeyInfo.title(input))时，在 Mac 上执行这个动作。", tint: Palette.desktop)
            VStack(spacing: 0) {
                SettingRow(title: "动作") {
                    MenuPicker(options: DesktopKind.allCases.map { ($0, $0.title) }, selection: action.kind) { action.kind = $0 }
                }
                if action.kind == .key {
                    RowDivider()
                    SettingRow(title: "按键") {
                        MenuPicker(options: keyOptions, selection: action.code, fallback: "虚拟键 \(action.code)") { action.code = $0 }
                    }
                    RowDivider()
                    SettingRow(title: "修饰键") { modifierToggles }
                }
            }
            .padding(.horizontal, 14)
            .panel(radius: 10, fill: Palette.raised)
            HStack(spacing: 10) {
                Text("映射结果").font(.system(size: 12)).foregroundStyle(Palette.text3)
                KeyCap(text: KeyInfo.glyph(input), symbol: KeyInfo.symbol(input), size: 26)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.text3)
                Text(action.label).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.desktop)
            }
            Text("手柄保存触发键，Mac 工作副本保存键鼠动作。切回白灯并启用 Mac 键鼠映射后，保持配置台打开。")
                .font(.system(size: 11.5)).foregroundStyle(Palette.text3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(StudioButtonStyle(kind: .secondary)).keyboardShortcut(.cancelAction)
                Button(model.liveReady ? "应用到手柄" : "保存到草稿") { model.edit { try $0.setDesktop(input, action) }; dismiss() }
                    .buttonStyle(StudioButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 480)
    }

    private var modifierToggles: some View {
        HStack(spacing: 5) {
            ForEach([1, 2, 4, 8], id: \.self) { bit in
                let on = action.modifiers & bit != 0
                Button {
                    if on { action.modifiers &= ~bit } else { action.modifiers |= bit }
                } label: {
                    Text([1: "⌃", 2: "⌥", 4: "⇧", 8: "⌘"][bit] ?? "")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Palette.text2)
                        .frame(width: 32, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(on ? AnyShapeStyle(Palette.desktop.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(0.06))))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help([1: "Control", 2: "Option", 4: "Shift", 8: "Command"][bit] ?? "")
            }
        }
    }
}
