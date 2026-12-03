import SwiftUI
import UniformTypeIdentifiers

private struct SavedMacro: Codable {
    var format = "Vader4Pro.Macro.1"
    var value: PadMacro
}

struct MacroDraft: Identifiable {
    let id = UUID()
    let original: Int?
    var value: PadMacro
}

private func durationText(_ ms: Int) -> String {
    ms >= 1000 ? String(format: "%.2f 秒", Double(ms) / 1000) : "\(ms) ms"
}

struct MacroPage: View {
    @ObservedObject var model: StudioModel
    let profile: PadProfile
    @Binding var editor: MacroDraft?
    var body: some View {
        let macros = (try? profile.readMacros()) ?? []
        let used = 6 + macros.reduce(0) { $0 + 4 + 4 * $1.steps.count }
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Metric(title: "已用宏", value: "\(macros.count) / 5", fraction: Double(macros.count) / 5, tint: Palette.macro)
                Metric(title: "板载宏空间", value: "\(Int((Double(used) / 538 * 100).rounded()))%", fraction: Double(used) / 538, tint: Palette.accent)
                Spacer()
                Button { newMacro(macros) } label: { Label("新建宏", systemImage: "plus") }
                    .buttonStyle(StudioButtonStyle(kind: .primary))
                    .disabled(macros.count >= 5)
            }
            if macros.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 22, weight: .medium)).foregroundStyle(Palette.macro)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Palette.macro.opacity(0.12)))
                    Text("这个预设还没有宏").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                    Text("新建一个宏，录制手柄动作，再给它选一个触发键。")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.text3)
                    Button { newMacro(macros) } label: { Label("新建宏", systemImage: "plus") }
                        .buttonStyle(StudioButtonStyle(kind: .secondary, small: true)).padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .panel()
            }
            ForEach(macros) { m in
                MacroCard(macro: m) { editor = MacroDraft(original: m.trigger, value: m) }
            }
        }
    }
    private func newMacro(_ macros: [PadMacro]) {
        let free = PadKey.inputs.first { key in !macros.contains { $0.trigger == key.id } }
        editor = MacroDraft(original: nil, value: PadMacro(trigger: free?.id ?? 19, mode: 1, interval: 30, steps: []))
    }
}

private struct Metric: View {
    let title: String
    let value: String
    let fraction: Double
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                Spacer(minLength: 10)
                Text(value).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Palette.text)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(tint).frame(width: max(4, geo.size.width * min(1, fraction)))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(width: 190)
        .panel(radius: 12)
    }
}

private struct MacroCard: View {
    let macro: PadMacro
    let edit: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                KeyCap(text: KeyInfo.glyph(macro.trigger), symbol: KeyInfo.symbol(macro.trigger), size: 36, tint: Palette.macro)
                VStack(alignment: .leading, spacing: 5) {
                    Text("按 \(KeyInfo.title(macro.trigger)) 触发").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Palette.text)
                    HStack(spacing: 8) {
                        Chip(text: PadMacro.modes[macro.mode] ?? "模式 \(macro.mode)", tint: Palette.macro)
                        Text("\(macro.steps.count) 个动作 · 时长 \(durationText(macro.steps.last?.ms ?? 0))")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                        if macro.mode == 2 || macro.mode == 3 {
                            Text("· 间隔 \(macro.interval) ms").font(.system(size: 11.5)).foregroundStyle(Palette.text3)
                        }
                    }
                }
                Spacer()
                Button(action: edit) { Label("编辑", systemImage: "slider.horizontal.3") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary, small: true))
            }
            if !macro.steps.isEmpty {
                MacroTimeline(steps: macro.steps)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
            }
        }
        .card(padding: 18)
    }
}

/// Press-to-release bars for each key in a macro, like a piano roll.
struct MacroTimeline: View {
    let steps: [MacroStep]
    var maxLanes = 6
    private struct Lane {
        let key: Int
        var spans: [(Int, Int)] = []
        var marks: [Int] = []
    }
    private var parsed: (lanes: [Lane], end: Int) {
        let end = max(10, steps.map(\.ms).max() ?? 0)
        var order: [Int] = [], lanes: [Int: Lane] = [:], open: [Int: Int] = [:]
        for s in steps {
            let id = [2, 3].contains(s.event) ? 1000 + s.event : s.key
            if lanes[id] == nil { lanes[id] = Lane(key: id); order.append(id) }
            switch s.event {
            case 1: if open[id] == nil { open[id] = s.ms }
            case 0:
                if let start = open.removeValue(forKey: id) { lanes[id]?.spans.append((start, s.ms)) } else { lanes[id]?.marks.append(s.ms) }
            default: lanes[id]?.marks.append(s.ms)
            }
        }
        for (id, start) in open { lanes[id]?.spans.append((start, end)) }
        return (order.compactMap { lanes[$0] }, end)
    }
    private func label(_ id: Int) -> String {
        if id == 1002 { return "左摇" }
        if id == 1003 { return "右摇" }
        return KeyInfo.glyph(id)
    }
    var body: some View {
        let data = parsed
        let shown = Array(data.lanes.prefix(maxLanes))
        let laneHeight: CGFloat = 20
        VStack(alignment: .leading, spacing: 6) {
            Canvas { ctx, size in
                let left: CGFloat = 40
                let width = max(1, size.width - left - 4)
                func x(_ ms: Int) -> CGFloat { left + CGFloat(ms) / CGFloat(data.end) * width }
                for i in 0...4 {
                    let gx = left + CGFloat(i) / 4 * width
                    ctx.stroke(Path { p in p.move(to: CGPoint(x: gx, y: 0)); p.addLine(to: CGPoint(x: gx, y: size.height)) },
                               with: .color(Color.white.opacity(i == 0 ? 0.1 : 0.05)), lineWidth: 1)
                }
                for (row, lane) in shown.enumerated() {
                    let midY = CGFloat(row) * laneHeight + laneHeight / 2
                    ctx.draw(Text(label(lane.key)).font(.system(size: 11.5, weight: .bold, design: .rounded)).foregroundColor(Palette.text),
                             at: CGPoint(x: left - 10, y: midY), anchor: .trailing)
                    let bar = lane.key >= 1000 ? Palette.desktop : Palette.macro
                    for (a, b) in lane.spans {
                        let r = CGRect(x: x(a), y: midY - 5, width: max(4, x(b) - x(a)), height: 10)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 3.5),
                                 with: .linearGradient(Gradient(colors: [bar, bar.opacity(0.7)]), startPoint: CGPoint(x: r.minX, y: 0), endPoint: CGPoint(x: r.maxX, y: 0)))
                    }
                    for m in lane.marks {
                        let c = CGPoint(x: x(m), y: midY)
                        var diamond = Path()
                        diamond.move(to: CGPoint(x: c.x, y: c.y - 5)); diamond.addLine(to: CGPoint(x: c.x + 5, y: c.y))
                        diamond.addLine(to: CGPoint(x: c.x, y: c.y + 5)); diamond.addLine(to: CGPoint(x: c.x - 5, y: c.y)); diamond.closeSubpath()
                        ctx.fill(diamond, with: .color(bar))
                    }
                }
            }
            .frame(height: CGFloat(max(1, shown.count)) * laneHeight)
            HStack {
                Text("0").padding(.leading, 40)
                Spacer()
                if data.lanes.count > shown.count { Text("另有 \(data.lanes.count - shown.count) 个按键未显示") }
                Spacer()
                Text(durationText(data.end))
            }
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(Palette.text3)
        }
        .accessibilityLabel("宏时间轴，共 \(steps.count) 个动作")
    }
}

struct MacroEditor: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var model: StudioModel
    let original: Int?
    @State var macro: PadMacro
    @State private var control: CaptureFlag?
    @State private var error = ""
    @State private var deleteConfirm = false
    @State private var recordedHeld = Set<Int>()
    @State private var captureID = UUID()
    init(_ draft: MacroDraft, model: StudioModel) {
        self.model = model; original = draft.original; _macro = State(initialValue: draft.value)
    }

    private var triggerOptions: [(Int, String)] {
        let taken = ((try? model.draft?.image.readMacros()) ?? []).map(\.trigger).filter { $0 != original }
        var list = PadKey.inputs.filter { !taken.contains($0.id) }.map { ($0.id, $0.name) }
        if !PadKey.inputs.contains(where: { $0.id == macro.trigger }) { list.append((macro.trigger, PadKey.label(macro.trigger))) }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(icon: "waveform", title: original == nil ? "新建宏" : "编辑宏",
                        subtitle: "记录按下和松开的时间，精度 10 毫秒。", tint: Palette.macro)
            VStack(spacing: 0) {
                SettingRow(title: "触发键") {
                    MenuPicker(options: triggerOptions, selection: macro.trigger, fallback: PadKey.label(macro.trigger)) { macro.trigger = $0 }
                }
                RowDivider()
                SettingRow(title: "执行方式") {
                    Segmented(options: [1, 2, 3, 0].map { ($0, PadMacro.modes[$0] ?? "") }, selection: $macro.mode, small: true).fixedSize()
                }
                if macro.mode == 2 || macro.mode == 3 {
                    RowDivider()
                    SettingRow(title: "循环间隔", detail: "两次执行之间的等待时间") {
                        NumberStepper(value: macro.interval, range: 0...2550, step: 10, unit: " ms") { macro.interval = $0 }
                    }
                }
            }
            .padding(.horizontal, 14)
            .panel(radius: 10, fill: Palette.raised)
            .disabled(control != nil)

            sequenceHeader
            if control != nil {
                HStack(spacing: 9) {
                    StatusDot(color: Palette.danger, size: 8, glow: true)
                    Text("正在录制，现在操作手柄。第一次按下记为 0 ms。").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.text)
                    Spacer()
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.danger.opacity(0.1)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.danger.opacity(0.3)))
            }
            if !macro.steps.isEmpty {
                MacroTimeline(steps: macro.steps, maxLanes: 4)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
            }
            stepList
            if !error.isEmpty { Banner(text: error, icon: "xmark.octagon.fill", tint: Palette.danger) }
            HStack(spacing: 10) {
                if original != nil {
                    Button(role: .destructive) { deleteConfirm = true } label: { Label("删除宏", systemImage: "trash") }
                        .buttonStyle(StudioButtonStyle(kind: .destructive)).disabled(control != nil)
                }
                Spacer()
                Button("取消") { control?.stop(); dismiss() }
                    .buttonStyle(StudioButtonStyle(kind: .secondary)).keyboardShortcut(.cancelAction)
                Button(model.liveReady ? "应用到手柄" : "保存到草稿") { save() }
                    .buttonStyle(StudioButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
                    .disabled(control != nil || macro.steps.isEmpty)
            }
        }
        .padding(24).frame(width: 640)
        .onDisappear { captureID = UUID(); control?.stop(); model.recording = false }
        .alert("从这个预设移除宏？", isPresented: $deleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                model.edit { p in try p.setMacros(p.readMacros().filter { $0.trigger != original }) }; dismiss()
            }
        }
    }

    private var sequenceHeader: some View {
        HStack(spacing: 8) {
            Text("动作序列").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Palette.text)
            Text("\(macro.steps.count) 步").font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.text3)
            Spacer()
            if control != nil {
                Button { control?.stop() } label: { Label("停止录制", systemImage: "stop.fill") }
                    .buttonStyle(StudioButtonStyle(kind: .destructive, small: true))
            } else {
                Button { macroFile(save: false) } label: { Label("从宏库载入", systemImage: "folder") }
                    .buttonStyle(StudioButtonStyle(kind: .ghost, small: true))
                Button { macroFile(save: true) } label: { Label("存入宏库", systemImage: "square.and.arrow.down") }
                    .buttonStyle(StudioButtonStyle(kind: .ghost, small: true)).disabled(macro.steps.isEmpty)
                Button {
                    let last = macro.steps.last
                    macro.steps.append(MacroStep(ms: min(655350, (last?.ms ?? -50) + 50), key: last?.key ?? 7, event: last?.event == 1 ? 0 : 1))
                } label: { Label("添加", systemImage: "plus") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary, small: true)).disabled(macro.steps.count >= 132)
                Button { record() } label: { Label(macro.steps.isEmpty ? "录制手柄" : "重新录制", systemImage: "record.circle") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary, small: true))
                    .disabled(!model.mode.canRecord || model.busy)
            }
        }
    }

    private var stepList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(macro.steps.indices), id: \.self) { i in stepRow(i) }
                if macro.steps.isEmpty {
                    Text("录制一段操作，或者逐步添加按下、松开和摇杆动作。")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.text3)
                        .frame(maxWidth: .infinity).padding(.vertical, 34)
                }
            }
        }
        .frame(minHeight: 140, maxHeight: 280)
        .panel(radius: 10, fill: Palette.raised)
        .disabled(control != nil)
    }

    private func stepRow(_ i: Int) -> some View {
        let item = safe(i)
        let stick = [2, 3].contains(item.event)
        var events = [1, 0, 2, 3, 5].map { ($0, MacroStep.eventNames[$0] ?? "") }
        if MacroStep.eventNames[item.event] == nil { events.append((item.event, "动作 \(item.event)")) }
        let choices = stick ? PadKey.stick : PadKey.output
        var keys = choices.map { ($0.id, $0.name) }
        if !choices.contains(where: { $0.id == item.key }) { keys.append((item.key, PadKey.label(item.key))) }
        return HStack(spacing: 8) {
            Text("\(i + 1)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.text3).frame(width: 24, alignment: .trailing)
            HStack(spacing: 4) {
                TextField("时间", value: step(i, \.ms), format: .number.grouping(.never))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 58)
                Text("ms").font(.system(size: 11)).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.28)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.line))
            MenuPicker(options: events, selection: item.event) { v in
                guard macro.steps.indices.contains(i) else { return }
                let wasStick = [2, 3].contains(macro.steps[i].event)
                macro.steps[i].event = v
                if [2, 3].contains(v) != wasStick { macro.steps[i].key = [2, 3].contains(v) ? 160 : 7 }
            }
            MenuPicker(options: keys, selection: item.key) { v in
                if macro.steps.indices.contains(i) { macro.steps[i].key = v }
            }
            Spacer()
            Button { if macro.steps.indices.contains(i) { macro.steps.remove(at: i) } } label: {
                Image(systemName: "minus.circle").font(.system(size: 13)).foregroundStyle(Palette.text3)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("删除这一步")
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(i % 2 == 1 ? Color.white.opacity(0.02) : Color.clear)
    }

    private func safe(_ i: Int) -> MacroStep { macro.steps.indices.contains(i) ? macro.steps[i] : MacroStep(ms: 0, key: 7, event: 1) }
    private func step(_ i: Int, _ path: WritableKeyPath<MacroStep, Int>) -> Binding<Int> {
        Binding(get: { safe(i)[keyPath: path] }, set: { if macro.steps.indices.contains(i) { macro.steps[i][keyPath: path] = $0 } })
    }
    private func save() {
        guard var p = model.draft?.image else { return }
        do {
            var list = try p.readMacros()
            if let original, let i = list.firstIndex(where: { $0.trigger == original }) { list[i] = macro } else { list.append(macro) }
            try p.setMacros(list); model.edit { $0 = p }; dismiss()
        } catch { self.error = error.localizedDescription }
    }
    private func macroFile(save: Bool) {
        do {
            let dir = try WorkspaceFile.dir().appendingPathComponent("Macros", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let type = UTType(filenameExtension: "v4macro") ?? .data
            if save {
                guard var sample = model.draft?.image else { return }
                try sample.setMacros([macro])
                let panel = NSSavePanel(); panel.directoryURL = dir; panel.allowedContentTypes = [type]
                panel.nameFieldStringValue = "\(PadKey.label(macro.trigger))-宏.v4macro"
                if panel.runModal() == .OK, let url = panel.url {
                    try JSONEncoder().encode(SavedMacro(value: macro)).write(to: url, options: .atomic)
                }
            } else {
                let panel = NSOpenPanel(); panel.directoryURL = dir; panel.allowedContentTypes = [type]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard (1...20000).contains(size) else { throw StudioError("宏文件大小异常。") }
                let template = try JSONDecoder().decode(SavedMacro.self, from: Data(contentsOf: url))
                guard template.format == "Vader4Pro.Macro.1", var sample = model.draft?.image else { throw StudioError("无法识别此宏文件。") }
                var imported = template.value; imported.trigger = macro.trigger
                try sample.setMacros([imported]); macro = imported
            }
        } catch { self.error = error.localizedDescription }
    }
    private func record() {
        guard let all = try? model.draft?.image.readMacros() else { return }
        let otherBytes = all.filter { $0.trigger != original }.reduce(0) { $0 + 4 + 4 * $1.steps.count }
        let capacity = max(0, (528 - otherBytes) / 4)
        guard capacity >= 2 else { error = "这个预设的宏空间已满。"; return }
        let flag = CaptureFlag(), token = UUID()
        captureID = token; control = flag; model.recording = true; recordedHeld = []; error = ""
        let previous = macro.steps
        macro.steps = []
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try ButtonRecorder.listen(flag) { ms, key, down in
                    guard PadKey.output.contains(where: { $0.id == key }) else { return }
                    DispatchQueue.main.async {
                        guard captureID == token, control != nil, flag.active else { return }
                        if down {
                            guard !recordedHeld.contains(key) else { return }
                            guard macro.steps.count + recordedHeld.count + 2 <= capacity else { flag.stop(); return }
                            recordedHeld.insert(key)
                        } else if recordedHeld.remove(key) == nil { return }
                        macro.steps.append(MacroStep(ms: ms, key: key, event: down ? 1 : 0))
                        if macro.steps.count >= capacity { flag.stop() }
                    }
                }
                DispatchQueue.main.async {
                    guard captureID == token else { return }
                    let end = min(655350, (macro.steps.last?.ms ?? 0) + 10)
                    for k in recordedHeld.sorted() { macro.steps.append(MacroStep(ms: end, key: k, event: 0)) }
                    if macro.steps.isEmpty { macro.steps = previous }
                    control = nil; model.recording = false
                }
            } catch {
                DispatchQueue.main.async {
                    guard captureID == token else { return }
                    macro.steps = previous; control = nil; model.recording = false; self.error = error.localizedDescription
                }
            }
        }
    }
}
