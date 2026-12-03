import SwiftUI
import AppKit

final class StudioDelegate: NSObject, NSApplicationDelegate {
    weak var model: StudioModel?
    private var finishing = false
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    @MainActor func applicationWillTerminate(_ note:Notification){model?.desktopSession.stop();WhiteConnection.shared.disconnect()}
    @MainActor func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard let model, model.hasWork else { return .terminateNow }
        if !finishing {
            finishing = true
            Task { @MainActor in
                while model.hasWork { try? await Task.sleep(nanoseconds:100_000_000) }
                sender.reply(toApplicationShouldTerminate:true)
            }
        }
        return .terminateLater
    }
}

@main struct VaderStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioDelegate.self) var delegate
    @StateObject private var model=StudioModel()
    var body:some Scene {
        Window("黑武士配置台",id:"main") {
            StudioView(model:model).frame(minWidth:1000,minHeight:680)
                .onAppear { delegate.model=model }
                .onOpenURL { url in model.openFile(url) }
        }
        .defaultSize(width:1240,height:800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem){
                Button("打开预设备份…"){model.chooseFile()}.keyboardShortcut("o").disabled(model.busy || model.recording)
                Button("导出工作副本…"){model.export()}.keyboardShortcut("e",modifiers:[.command,.shift]).disabled(model.state.slots.isEmpty)
            }
            CommandMenu("手柄"){
                Button("读取四个板载预设"){model.readBoard()}.keyboardShortcut("r").disabled(!model.boardAvailable)
                Button("预览并写入当前预设…"){model.prepareWrite()}.keyboardShortcut("s",modifiers:[.command,.shift]).disabled(!model.boardAvailable || model.draft==nil)
                Divider()
                Button("备份手柄全部预设…"){model.backupHardware()}.disabled(!model.boardAvailable)
                Button("打开配置库…"){model.chooseFile(library:true)}.disabled(model.busy || model.recording)
            }
        }
    }
}
