import SwiftUI
import AppKit

// Renders every page and sheet offscreen into PNG files, for checking the interface without a display.
// Usage: snapshot <workspace-dir> <output-dir>

@main struct SnapshotMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let args = CommandLine.arguments
        guard args.count >= 3 else { print("usage: snapshot <workspace-dir> <output-dir>"); exit(2) }
        let workspace = URL(fileURLWithPath: args[1]), out = URL(fileURLWithPath: args[2])
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let only = args.count > 3 ? Set(args[3].split(separator: ",").map(String.init)) : nil
        let model = StudioModel(workspaceDirectory: workspace, openBoard: { throw StudioError("snapshot") })
        if let demo = ProcessInfo.processInfo.environment["VADER_DEMO"], !demo.isEmpty {
            loadDemo(URL(fileURLWithPath: demo), into: model)
        }
        func want(_ name: String) -> Bool { only == nil || only!.contains(name) }

        let pages: [(String, String, DeviceMode)] = [
            ("keys", "按键", .missing), ("keys-white", "按键", .whiteEditing), ("macro", "宏", .missing),
            ("sticks", "摇杆", .missing), ("triggers", "扳机", .missing), ("motion", "体感", .blue),
            ("vibration", "振动", .missing), ("lights", "灯效", .whiteEditing),
        ]
        for (name, screen, mode) in pages where want(name) {
            model.screen = screen
            model.mode = mode
            render(StudioView(model: model), CGSize(width: 1240, height: 800), out, name)
        }
        if want("keys-front") {
            model.screen = "按键"; model.mode = .blue
            render(StudioView(model: model, initialKey: 4), CGSize(width: 1240, height: 1180), out, "keys-front")
        }
        if want("hero") {
            model.screen = "按键"; model.mode = .whiteEditing
            render(StudioView(model: model, initialKey: 4), CGSize(width: 1240, height: 800), out, "hero")
        }
        for slot in 1...4 where want("lights-\(slot)") {
            model.state.selection = slot
            model.screen = "灯效"; model.mode = .whiteEditing
            render(StudioView(model: model), CGSize(width: 1240, height: 800), out, "lights-\(slot)")
        }
        model.state.selection = 3
        if want("keys-narrow") {
            model.screen = "按键"; model.mode = .white
            render(StudioView(model: model), CGSize(width: 1000, height: 660), out, "keys-narrow")
        }
        if want("lights-narrow") {
            model.screen = "灯效"; model.mode = .blue
            render(StudioView(model: model), CGSize(width: 1000, height: 660), out, "lights-narrow")
        }
        if want("sticks-narrow") {
            model.screen = "摇杆"; model.mode = .missing
            render(StudioView(model: model), CGSize(width: 1000, height: 660), out, "sticks-narrow")
        }
        if let image = model.draft?.image {
            let macros = (try? image.readMacros()) ?? []
            if want("sheet-macro") {
                let sample = macros.first ?? PadMacro(trigger: 19, mode: 2, interval: 30, steps: [
                    MacroStep(ms: 0, key: 4, event: 1), MacroStep(ms: 80, key: 4, event: 0), MacroStep(ms: 120, key: 7, event: 1),
                    MacroStep(ms: 300, key: 160, event: 2), MacroStep(ms: 400, key: 7, event: 0)])
                render(MacroEditor(MacroDraft(original: macros.first?.trigger, value: sample), model: model).sheetChrome(), nil, out, "sheet-macro")
            }
            if want("sheet-write") {
                var after = image
                try? after.rename("新预设")
                let plan = WritePreview(slot: model.selected, board: "x", before: image, after: after, externalChange: true)
                render(WritePreviewSheet(plan: plan, model: model).sheetChrome(), nil, out, "sheet-write")
            }
            if want("sheet-desktop") {
                render(DesktopEditor(model: model, input: 19, action: DesktopAction(kind: .key, code: 49, modifiers: 8)).sheetChrome(), nil, out, "sheet-desktop")
            }
        }
        if want("sheet-help") { render(HelpView(firmware: "1.0.5").sheetChrome(), nil, out, "sheet-help") }
        if want("sheet-library") { render(LibraryView(model: model).sheetChrome(), nil, out, "sheet-library") }
        if want("empty") {
            let empty = StudioModel(workspaceDirectory: workspace.deletingLastPathComponent().appendingPathComponent("empty-\(UUID().uuidString)"),
                                    openBoard: { throw StudioError("snapshot") })
            empty.mode = .white
            render(StudioView(model: empty), CGSize(width: 1240, height: 800), out, "empty")
        }
        exit(0)
    }

    // Fills the model with the synthetic presets from Tests/make-fixtures.py. Nothing is saved to disk.
    // Slot 3 gets two remaps and the flowing light preset so the screenshots show those features.
    @MainActor static func loadDemo(_ url: URL, into model: StudioModel) {
        guard let choices = try? ImportFile.load(url),
              let choice = choices.max(by: { $0.slots.count < $1.slots.count }) else {
            print("demo: cannot read", url.path); return
        }
        for (n, image) in choice.slots {
            var shown = image
            if n == 3 {
                try? shown.mapKey(16, to: 14)
                try? shown.mapKey(17, to: 15)
                shown.setLightPreset(1)
            }
            model.state.slots[n] = SlotDraft(image: shown, origin: "示例", baseline: shown, boardID: nil, dirty: false)
        }
        model.state.selection = 3
    }

    @MainActor static func render<V: View>(_ view: V, _ size: CGSize?, _ dir: URL, _ name: String) {
        let host = NSHostingView(rootView: AnyView(view))
        let fitting = size ?? host.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: fitting),
                              styleMask: size == nil ? [.borderless] : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.setContentSize(fitting)
        host.frame = CGRect(origin: .zero, size: fitting)
        let until = Date().addingTimeInterval(1.2)
        while Date() < until {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.03))
            host.layoutSubtreeIfNeeded()
        }
        let target: NSView = (size != nil ? window.contentView?.superview : nil) ?? host
        let bounds = target.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = bounds.size
        target.cacheDisplay(in: bounds, to: rep)
        let url = dir.appendingPathComponent(name + ".png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote", url.path, Int(bounds.width), "x", Int(bounds.height))
        window.close()
    }
}
