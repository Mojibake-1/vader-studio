import SwiftUI
import AppKit

extension PadProfile {
    mutating func setStick(side: Int, kind: Int? = nil, start: Int? = nil, edge: Int? = nil, point: (Int,Int)? = nil) {
        let o=109+7*side, e=790+12*side
        var c=Array(config[o..<o+7]).map(Int.init)
        var outer=Int(config[e+11])
        let oldLo=min(127,c[1]), oldHi=127-(outer<=127 ? outer : 0)
        if let kind {
            c[0]=kind
            if (0...2).contains(kind) { c[1]=0; c[2]=64; c[3]=[64,96,32][kind]; c[4]=127; c[5]=127; outer=0 }
        }
        if start != nil || edge != nil {
            if let edge { outer=max(0,min(127,edge)) }
            let hi=127-(outer<=127 ? outer : 0), lo=min(hi,max(0,start ?? c[1]))
            for i in [2,4] {
                let fraction=oldHi>oldLo ? min(1,max(0,Double(c[i]-oldLo)/Double(oldHi-oldLo))) : 0
                c[i]=lo+Int((fraction*Double(hi-lo)).rounded())
            }
            c[0]=3; c[1]=lo
        }
        if let (index,value)=point, (2...5).contains(index) {
            let hi=127-(outer<=127 ? outer : 0)
            let bounds: ClosedRange<Int>
            switch index {
            case 2: bounds=min(c[1],hi)...max(min(c[4],hi),min(c[1],hi))
            case 3: bounds=0...min(127,c[5])
            case 4: bounds=min(c[2],hi)...hi
            default: bounds=min(127,c[3])...127
            }
            c[index]=max(bounds.lowerBound,min(bounds.upperBound,value)); c[0]=3
        }
        func pct(_ x:Int)->Double {(Double(x)*100/127).rounded()}
        typealias P=(x:Double,y:Double)
        let startPt:P=(pct(c[1]),0), endPt:P=(100-pct(outer<=127 ? outer : 0),100-pct(max(0,outer-127)))
        var p1:P=(pct(c[2]),pct(c[3])), p2:P=(pct(c[4]),pct(c[5]))
        if p2.x<=p1.x && p1.y<p2.y && p1.x==0 {p1=p2}
        if p2.x<=p1.x && p1.y<p2.y && p1.x==100 {p2=p1}
        func blend(_ a:P,_ b:P,_ x:Double)->Double {a.x==b.x ? a.y : a.y+(b.y-a.y)*(x-a.x)/(b.x-a.x)}
        for i in 0..<9 {
            let x=Double(i*100/8), y:Double
            if x<=startPt.x { y=p1.x==0 ? blend(p1,p2,x) : 0 }
            else if x<=p1.x { y=blend(startPt,p1,x) } else if x<=p2.x { y=blend(p1,p2,x) }
            else if x<endPt.x { y=blend(p2,endPt,x) } else {y=100}
            config[e+1+i]=UInt8(clamping:Int(floor(y+50)))
        }
        config.replaceSubrange(o..<o+7,with:c.map{UInt8(clamping:$0)}); config[e+11]=UInt8(clamping:outer)
    }
}

struct TuningPage: View {
    @ObservedObject var model: StudioModel
    let profile: PadProfile
    let page: String
    @State private var side = 0
    @State private var frame = 0
    @State private var detailLights = false
    private let positions = ["底部", "右中", "右上", "左上", "左中"]
    private func byte(_ index: Int, light: Bool = false) -> Int { Int(light ? profile.lighting[index] : profile.config[index]) }
    private func put(_ i: Int, _ v: Int, light: Bool = false) {
        model.edit {
            if light {
                if [2, 4].contains(i) { $0.lighting[8] = 0 }
                $0.lighting[i] = UInt8(clamping: v)
            } else { $0.config[i] = UInt8(clamping: v) }
        }
    }
    private static func percent(_ max: Int) -> (Int) -> String {
        { "\(Int((Double($0) * 100 / Double(max)).rounded()))%" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if page == "摇杆" || page == "扳机" {
                Segmented(options: [(0, page == "摇杆" ? "左摇杆" : "左扳机 LT"), (1, page == "摇杆" ? "右摇杆" : "右扳机 RT")],
                          selection: $side).fixedSize()
            }
            switch page {
            case "摇杆": sticks
            case "扳机": triggers
            case "体感": motion
            case "振动": vibration
            default: lights
            }
        }
    }

    // MARK: Sticks

    @ViewBuilder private var sticks: some View {
        let o = 109 + 7 * side, e = 790 + 12 * side
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                curveCard(o, e).frame(minWidth: 380, maxWidth: .infinity)
                deadzoneCard(o, e).frame(width: 340)
            }
            VStack(spacing: 16) {
                curveCard(o, e)
                deadzoneCard(o, e)
            }
        }
    }

    private func curveCard(_ o: Int, _ e: Int) -> some View {
        let kind = byte(o)
        let points = (0..<9).map { i in CGPoint(x: Double(i) / 8, y: max(0, min(1, Double(byte(e + 1 + i) - 50) / 100))) }
        let edge = byte(e + 11) <= 127 ? byte(e + 11) : 0
        let handles = kind == 3 ? [CGPoint(x: Double(byte(o + 2)) / 127, y: Double(byte(o + 3)) / 127),
                                   CGPoint(x: Double(byte(o + 4)) / 127, y: Double(byte(o + 5)) / 127)] : []
        let names = ["控制点 1 · 输入", "控制点 1 · 输出", "控制点 2 · 输入", "控制点 2 · 输出"]
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "响应曲线", subtitle: "横轴是摇杆推动的幅度，纵轴是游戏收到的输出", icon: "point.topleft.down.to.point.bottomright.curvepath")
            Segmented(options: [(0, "默认"), (1, "快速"), (2, "缓慢"), (3, "自定义")],
                      selection: Binding(get: { kind }, set: { v in model.edit { $0.setStick(side: side, kind: v) } }), fill: true)
            CurveGraph(points: points, start: Double(byte(o + 1)) / 127, end: 1 - Double(edge) / 127, handles: handles)
                .frame(height: 230)
            if kind == 3 {
                VStack(spacing: 0) {
                    ForEach([2, 3, 4, 5], id: \.self) { i in
                        SliderRow(title: names[i - 2], value: byte(o + i), range: 0...127, labelWidth: 118, display: Self.percent(127)) { v in
                            model.edit { $0.setStick(side: side, point: (i, v)) }
                        }
                    }
                }
            } else {
                Text("选「自定义」可以拖动两个控制点。").font(.system(size: 11.5)).foregroundStyle(Palette.text3)
            }
        }
        .card(padding: 18)
    }

    private func deadzoneCard(_ o: Int, _ e: Int) -> some View {
        let edge = byte(e + 11) <= 127 ? byte(e + 11) : 0
        return VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "死区与范围", subtitle: "死区里的细小晃动会被忽略", icon: "circle.dashed")
            DeadzoneDiagram(inner: Double(byte(o + 1)) / 127, outer: Double(edge) / 127, square: byte(e + 10) == 0)
                .frame(height: 176)
                .padding(.vertical, 4)
            SliderRow(title: "中心死区", value: byte(o + 1), range: 0...127, labelWidth: 70, tint: Palette.danger, display: Self.percent(127)) { v in
                model.edit { $0.setStick(side: side, start: v) }
            }
            SliderRow(title: "边缘死区", value: edge, range: 0...127, labelWidth: 70, tint: Palette.macro, display: Self.percent(127)) { v in
                model.edit { $0.setStick(side: side, edge: v) }
            }
            RowDivider()
            SettingRow(title: "摇杆范围") {
                Segmented(options: [(0, "方形"), (1, "圆形")], selection: Binding(get: { byte(e + 10) }, set: { put(e + 10, $0) }), small: true)
                    .fixedSize()
            }
        }
        .card(padding: 18)
    }

    // MARK: Triggers

    @ViewBuilder private var triggers: some View {
        let o = 123 + 7 * side
        let start = byte(o + 1), end = byte(o + 6)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "触发行程", subtitle: "起点之前不响应，到终点就算按到底", icon: "dial.medium")
            CurveGraph(points: [CGPoint(x: 0, y: 0), CGPoint(x: Double(start) / 255, y: 0), CGPoint(x: Double(end) / 255, y: 1), CGPoint(x: 1, y: 1)],
                       start: Double(start) / 255, end: Double(end) / 255, handles: [], xLabel: "按压深度", yLabel: "输出")
                .frame(height: 210)
            TriggerTravel(start: Double(start) / 255, end: Double(end) / 255)
            VStack(spacing: 0) {
                SliderRow(title: "起点", detail: "从这里开始响应", value: start, range: 0...255, labelWidth: 100, display: Self.percent(255)) { v in
                    model.edit { p in
                        let n = UInt8(clamping: min(v, max(0, Int(p.config[o + 6]) - 1)))
                        p.config[o + 1] = n; p.config[o + 2] = n; p.config[o + 3] = n
                    }
                }
                SliderRow(title: "终点", detail: "到这里算按满", value: end, range: 0...255, labelWidth: 100, display: Self.percent(255)) { v in
                    model.edit { p in
                        let n = UInt8(clamping: max(v, min(255, Int(p.config[o + 1]) + 1)))
                        p.config[o + 6] = n; p.config[o + 4] = n; p.config[o + 5] = n
                    }
                }
            }
        }
        .card(padding: 18)
    }

    // MARK: Motion

    @ViewBuilder private var motion: some View {
        let target = byte(137)
        let keys = [(255, "无")] + PadKey.inputs.map { ($0.id, $0.name) }
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "体感映射", subtitle: "转动手柄来控制摇杆或鼠标", icon: "gyroscope").padding(.bottom, 8)
            SettingRow(title: "映射为") {
                Segmented(options: [(0, "关闭"), (1, "左摇杆"), (2, "右摇杆"), (3, "鼠标")],
                          selection: Binding(get: { target }, set: { v in
                              model.edit { p in
                                  let old = p.config[137]; p.config[137] = UInt8(v)
                                  if v == 3 { p.config[140] = 0 } else if old == 3 && p.config[140] == 0 { p.config[140] = 15 }
                              }
                          }), small: true).fixedSize()
            }
            if target == 0 {
                Text("体感关闭时，转动手柄不会影响游戏。选择一种映射后，可以设置触发键、灵敏度和场景。")
                    .font(.system(size: 12)).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            } else {
                RowDivider()
                SettingRow(title: "启用方式") {
                    Segmented(options: [(0, "点击切换"), (1, "按住启用")], selection: Binding(get: { byte(139) }, set: { put(139, $0) }), small: true).fixedSize()
                }
                RowDivider()
                SettingRow(title: "触发键", detail: "按这个键开启或关闭体感") {
                    MenuPicker(options: keys, selection: byte(138), fallback: PadKey.label(byte(138))) { put(138, $0) }
                }
                RowDivider()
                SettingRow(title: "第二触发键") {
                    MenuPicker(options: keys, selection: byte(144), fallback: PadKey.label(byte(144))) { put(144, $0) }
                }
                RowDivider()
                SettingRow(title: "场景") {
                    Segmented(options: [(0, "射击"), (1, "竞速")], selection: Binding(get: { byte(143) }, set: { put(143, $0) }), small: true).fixedSize()
                }
            }
        }
        .card(padding: 18)
        if target != 0 {
            VStack(alignment: .leading, spacing: 0) {
                CardHeader(title: "灵敏度", icon: "speedometer").padding(.bottom, 8)
                SliderRow(title: "水平灵敏度", value: byte(141), range: 0...100, display: Self.percent(100)) { put(141, $0) }
                SliderRow(title: "垂直灵敏度", value: byte(142), range: 0...100, display: Self.percent(100)) { put(142, $0) }
                if target != 3 {
                    SliderRow(title: "死区补偿", value: byte(140), range: 0...100, display: Self.percent(100)) { put(140, $0) }
                }
            }
            .card(padding: 18)
        }
    }

    // MARK: Vibration

    @ViewBuilder private var vibration: some View {
        let on = byte(145) == 0
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "握把振动", subtitle: on ? "游戏发出振动时，左右握把分别响应" : "振动已关闭", icon: "waveform") {
                Toggle("启用振动", isOn: Binding(get: { on }, set: { put(145, $0 ? 0 : 1) })).toggleStyle(.switch).labelsHidden()
            }
            HStack(spacing: 14) {
                MotorGauge(title: "左马达", value: byte(149), on: on)
                MotorGauge(title: "右马达", value: byte(153), on: on)
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                SliderRow(title: "左马达", value: byte(149), range: 0...100, display: Self.percent(100)) { put(149, $0) }
                SliderRow(title: "右马达", value: byte(153), range: 0...100, display: Self.percent(100)) { put(153, $0) }
            }
            .disabled(!on)
        }
        .card(padding: 18)
    }

    // MARK: Lights

    @ViewBuilder private var lights: some View {
        let last = min(9, byte(4, light: true)), selectedFrame = min(frame, last)
        let mode = byte(8, light: true)
        let selected = PadProfile.lightPresets.indices.contains(mode) ? mode : 0
        LightHero(profile: profile, deviceMode: model.mode, preset: selected)
        HStack(spacing: 8) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { i in
                let on = i == selected
                LightModeTile(index: i, profile: profile, on: on) {
                    if on && model.liveReady { model.applyCurrentLights() } else { model.edit { $0.setLightPreset(i) } }
                    frame = 0
                }
            }
        }
        if model.draft?.dirty == true {
            HStack(spacing: 10) {
                Image(systemName: "info.circle").font(.system(size: 12.5)).foregroundStyle(Palette.accentHi)
                Text(model.mode.configurable ? "可以把当前草稿的灯效单独应用到手柄。" : "连接手柄后可以应用当前灯效。")
                    .font(.system(size: 12.5)).foregroundStyle(Palette.text2)
                Spacer()
                Button(action: model.applyCurrentLights) { Label("应用当前灯效", systemImage: "light.max") }
                    .buttonStyle(StudioButtonStyle(kind: .secondary, small: true))
                    .disabled(!model.boardAvailable || model.state.pending != nil)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .panel(radius: 12)
        }
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "灯光参数", icon: "slider.horizontal.3").padding(.bottom, 8)
            SliderRow(title: "亮度", value: byte(6, light: true), range: 0...100, display: { "\($0)%" }) { put(6, $0, light: true) }
            if last > 0 {
                SliderRow(title: "每步时长", detail: "动画每一帧停留的时间", value: min(100, max(1, byte(5, light: true))), range: 1...100,
                          display: { $0 >= 10 ? String(format: "%.1f 秒", Double($0) / 10) : "\($0 * 100) ms" }) { put(5, $0, light: true) }
            }
        }
        .card(padding: 18)
        .disabled(selected == 6)
        frameEditor(last: last, selectedFrame: selectedFrame)
            .disabled(selected == 6)
    }

    private func frameEditor(last: Int, selectedFrame: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.snappy(duration: 0.25)) { detailLights.toggle() } } label: {
                CardHeader(title: "逐帧编辑", subtitle: "自己设定每一帧里五个灯区的颜色", icon: "square.stack.3d.down.right") {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.text3)
                        .rotationEffect(.degrees(detailLights ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if detailLights {
                VStack(spacing: 0) {
                    SettingRow(title: "按键触发动画", detail: "按下按键时才播放") {
                        Toggle("按键触发动画", isOn: Binding(get: { byte(2, light: true) == 1 }, set: { put(2, $0 ? 1 : 0, light: true) }))
                            .toggleStyle(.switch).labelsHidden()
                    }
                    RowDivider()
                    SettingRow(title: "动画步数") {
                        NumberStepper(value: last + 1, range: 1...10) { v in put(4, v - 1, light: true); frame = min(frame, v - 1) }
                    }
                }
                HStack(spacing: 6) {
                    ForEach(0...last, id: \.self) { i in
                        Button { frame = i } label: {
                            VStack(spacing: 5) {
                                Capsule()
                                    .fill(LinearGradient(colors: LightFrames.frame(profile.lighting, i), startPoint: .leading, endPoint: .trailing))
                                    .frame(height: 6)
                                Text("\(i + 1)").font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(i == selectedFrame ? Palette.text : Palette.text3)
                            }
                            .padding(.horizontal, 7).padding(.vertical, 7)
                            .frame(width: 52)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(i == selectedFrame ? Palette.accent.opacity(0.16) : Color.white.opacity(0.035)))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(i == selectedFrame ? Palette.accent.opacity(0.7) : Palette.line))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                ZoneEditor(profile: profile, frame: selectedFrame, names: positions) { pos, color in
                    let i = 20 + 30 * pos + 3 * selectedFrame
                    model.edit { p in
                        p.lighting[8] = 0
                        p.lighting[i] = UInt8(clamping: Int((color.redComponent * 255).rounded()))
                        p.lighting[i + 1] = UInt8(clamping: Int((color.greenComponent * 255).rounded()))
                        p.lighting[i + 2] = UInt8(clamping: Int((color.blueComponent * 255).rounded()))
                    }
                }
            }
        }
        .card(padding: 18)
    }
}

// MARK: - Graphs

struct CurveGraph: View {
    let points: [CGPoint]
    var start: Double = 0
    var end: Double = 1
    var handles: [CGPoint] = []
    var xLabel = "输入"
    var yLabel = "输出"
    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 26)
            func p(_ v: CGPoint) -> CGPoint { CGPoint(x: rect.minX + v.x * rect.width, y: rect.maxY - v.y * rect.height) }
            ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(Color.black.opacity(0.22)))
            if start > 0.001 {
                ctx.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * start, height: rect.height)), with: .color(Palette.danger.opacity(0.08)))
            }
            if end < 0.999 {
                ctx.fill(Path(CGRect(x: rect.minX + rect.width * end, y: rect.minY, width: rect.width * (1 - end), height: rect.height)),
                         with: .color(Palette.macro.opacity(0.07)))
            }
            for i in 1..<4 {
                let f = CGFloat(i) / 4
                var grid = Path()
                grid.move(to: CGPoint(x: rect.minX + f * rect.width, y: rect.minY)); grid.addLine(to: CGPoint(x: rect.minX + f * rect.width, y: rect.maxY))
                grid.move(to: CGPoint(x: rect.minX, y: rect.minY + f * rect.height)); grid.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + f * rect.height))
                ctx.stroke(grid, with: .color(Color.white.opacity(0.05)), lineWidth: 1)
            }
            var diagonal = Path()
            diagonal.move(to: p(CGPoint(x: 0, y: 0))); diagonal.addLine(to: p(CGPoint(x: 1, y: 1)))
            ctx.stroke(diagonal, with: .color(Color.white.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            guard let first = points.first else { return }
            var line = Path()
            line.move(to: p(first))
            for v in points.dropFirst() { line.addLine(to: p(v)) }
            var area = line
            area.addLine(to: p(CGPoint(x: points.last?.x ?? 1, y: 0))); area.addLine(to: p(CGPoint(x: first.x, y: 0))); area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [Palette.accent.opacity(0.32), Palette.accent.opacity(0.02)]),
                                                 startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 5))
                layer.stroke(line, with: .color(Palette.accent.opacity(0.7)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            ctx.stroke(line, with: .color(Palette.accentHi), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            for h in handles {
                let c = p(h)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(Color(hex: 0xF3F5F9)))
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(Palette.accent), lineWidth: 2.5)
            }
            ctx.draw(Text(yLabel).font(.system(size: 10)).foregroundColor(Palette.text3), at: CGPoint(x: rect.minX + 8, y: rect.minY + 8), anchor: .topLeading)
            ctx.draw(Text(xLabel).font(.system(size: 10)).foregroundColor(Palette.text3), at: CGPoint(x: rect.maxX, y: size.height - 2), anchor: .bottomTrailing)
            ctx.draw(Text("0").font(.system(size: 10)).foregroundColor(Palette.text3), at: CGPoint(x: rect.minX, y: size.height - 2), anchor: .bottomLeading)
        }
        .accessibilityLabel("输入到输出的响应曲线")
    }
}

private struct DeadzoneDiagram: View {
    let inner: Double
    let outer: Double
    let square: Bool
    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height) - 4
            let box = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
            let center = CGPoint(x: box.midX, y: box.midY)
            func shape(_ r: CGRect) -> Path { square ? Path(roundedRect: r, cornerRadius: r.width * 0.08) : Path(ellipseIn: r) }
            ctx.fill(shape(box), with: .color(Color.white.opacity(0.035)))
            if outer > 0.001 {
                var band = shape(box)
                band.addPath(shape(box.insetBy(dx: side / 2 * outer, dy: side / 2 * outer)))
                ctx.fill(band, with: .color(Palette.macro.opacity(0.22)), style: FillStyle(eoFill: true))
            }
            var cross = Path()
            cross.move(to: CGPoint(x: box.minX, y: center.y)); cross.addLine(to: CGPoint(x: box.maxX, y: center.y))
            cross.move(to: CGPoint(x: center.x, y: box.minY)); cross.addLine(to: CGPoint(x: center.x, y: box.maxY))
            ctx.stroke(cross, with: .color(Color.white.opacity(0.08)), lineWidth: 1)
            ctx.stroke(shape(box), with: .color(Color.white.opacity(0.2)), lineWidth: 1.2)
            let r = side / 2 * inner
            if r > 0.5 {
                let dz = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: dz), with: .color(Palette.danger.opacity(0.22)))
                ctx.stroke(Path(ellipseIn: dz), with: .color(Palette.danger.opacity(0.75)), lineWidth: 1.2)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)), with: .color(Palette.accentHi))
        }
        .accessibilityLabel("摇杆死区示意")
    }
}

private struct TriggerTravel: View {
    let start: Double
    let end: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.accent.opacity(0.55), Palette.accentHi], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, w * (end - start)))
                        .offset(x: w * start)
                }
            }
            .frame(height: 8)
            HStack {
                Text("不响应 \(Int((start * 100).rounded()))%")
                Spacer()
                Text("有效行程 \(Int(((end - start) * 100).rounded()))%").foregroundStyle(Palette.accentHi)
                Spacer()
                Text("按满后 \(Int(((1 - end) * 100).rounded()))%")
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(Palette.text3)
        }
    }
}

private struct MotorGauge: View {
    let title: String
    let value: Int
    let on: Bool
    var body: some View {
        let fraction = on ? Double(min(100, max(0, value))) / 100 : 0
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(AngularGradient(colors: [Palette.accent.opacity(0.6), Palette.accentHi], center: .center),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text(on ? "\(value)%" : "关").font(.system(size: 20, weight: .semibold).monospacedDigit()).foregroundStyle(on ? Palette.text : Palette.text3)
                    Image(systemName: "waveform").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.text3)
                }
            }
            .frame(width: 96, height: 96)
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.text2)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: 220)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.2)))
    }
}

// MARK: - Light views

private let lightIcons = ["slider.horizontal.3", "water.waves", "wind", "circle.lefthalf.filled", "hand.tap", "sun.max", "power"]
private let lightNotes = ["逐帧设定五个灯区", "颜色沿灯带流动", "主色缓缓明暗", "六种颜色循环过渡", "按下按键时亮起", "保持当前颜色", "灯带熄灭"]

private struct LightHero: View {
    let profile: PadProfile
    let deviceMode: DeviceMode
    let preset: Int
    var body: some View {
        ZStack(alignment: .topLeading) {
            PadRender(face: .front, lighting: profile.lighting, mode: deviceMode, animate: preset != 6 && profile.lighting[4] > 0, inset: 0,
                      focus: CGRect(x: 360, y: 20, width: 950, height: 520))
            LinearGradient(colors: [Palette.stage.opacity(0), Palette.stage.opacity(0.92)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 5) {
                Text("当前灯效").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.text3)
                Text(PadProfile.lightPresets[preset]).font(.system(size: 26, weight: .bold)).foregroundStyle(Palette.text)
                Text(lightNotes[preset]).font(.system(size: 12.5)).foregroundStyle(Palette.text2)
            }
            .padding(22)
            VStack {
                Spacer()
                HStack(spacing: 14) {
                    Label("亮度 \(min(100, Int(profile.lighting[6])))%", systemImage: "sun.max")
                    if profile.lighting[4] > 0 { Label("\(Int(profile.lighting[4]) + 1) 帧动画", systemImage: "film") }
                    if profile.lighting[2] == 1 { Label("按键触发", systemImage: "hand.tap") }
                    Spacer()
                }
                .labelStyle(TightLabelStyle())
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Palette.text2)
                .padding(.horizontal, 22).padding(.bottom, 16)
            }
        }
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .panel(fill: Palette.stage)
        .accessibilityElement(children: .combine)
    }
}

private struct LightModeTile: View {
    let index: Int
    let profile: PadProfile
    let on: Bool
    let action: () -> Void
    @State private var hovering = false
    private var preview: [Color] {
        var p = profile
        if index != 0 { p.setLightPreset(index) }
        return LightFrames.frame(p.lighting, 0)
    }
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: lightIcons[index])
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(on ? Palette.accentHi : Palette.text2)
                    .frame(height: 20)
                Text(PadProfile.lightPresets[index]).font(.system(size: 12.5, weight: on ? .semibold : .medium))
                    .foregroundStyle(on ? Palette.text : Palette.text2)
                Capsule()
                    .fill(LinearGradient(colors: preview, startPoint: .leading, endPoint: .trailing))
                    .frame(height: 4)
                    .padding(.horizontal, 6)
                    .opacity(index == 6 ? 0.2 : 0.95)
            }
            .padding(.vertical, 12).padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(on ? Palette.accent.opacity(0.13) : Color.white.opacity(hovering ? 0.055 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(on ? Palette.accent.opacity(0.75) : Palette.line, lineWidth: on ? 1.3 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .accessibilityLabel(PadProfile.lightPresets[index])
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Five colour wells laid out along the V of the light bar.
private struct ZoneEditor: View {
    let profile: PadProfile
    let frame: Int
    let names: [String]
    let set: (Int, NSColor) -> Void
    private let xs: [CGFloat] = [0.08, 0.29, 0.5, 0.71, 0.92]
    private let ys: [CGFloat] = [0.18, 0.5, 0.82, 0.5, 0.18]
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let colors = LightFrames.frame(profile.lighting, frame)
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: xs[0] * w, y: ys[0] * h))
                    for k in 1..<5 { p.addLine(to: CGPoint(x: xs[k] * w, y: ys[k] * h)) }
                }
                .stroke(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .opacity(0.8)
                ForEach(0..<5, id: \.self) { k in
                    let zone = LightFrames.order[k]
                    let i = 20 + 30 * zone + 3 * frame
                    VStack(spacing: 4) {
                        ColorPicker(names[zone], selection: Binding(get: {
                            Color(.sRGB, red: Double(profile.lighting[i]) / 255, green: Double(profile.lighting[i + 1]) / 255,
                                  blue: Double(profile.lighting[i + 2]) / 255, opacity: 1)
                        }, set: { value in
                            guard let color = NSColor(value).usingColorSpace(.sRGB) else { return }
                            set(zone, color)
                        }), supportsOpacity: false)
                        .labelsHidden()
                        Text(names[zone]).font(.system(size: 11)).foregroundStyle(Palette.text3)
                    }
                    .position(x: xs[k] * w, y: ys[k] * h)
                }
            }
        }
        .frame(height: 170)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.2)))
    }
}
