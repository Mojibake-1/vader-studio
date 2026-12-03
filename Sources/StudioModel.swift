import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct WritePreview: Identifiable {
    let id = UUID()
    let slot: Int, board: String
    let before: PadProfile, after: PadProfile
    let externalChange: Bool
}
struct OpenBackup: Identifiable {
    let id = UUID()
    let choices: [ImportChoice]
}
private struct LiveEdit {
    let slot:Int, before:PadProfile
    var after:PadProfile
    var includeLights:Bool
}

@MainActor final class StudioModel: ObservableObject {
    @Published var state = WorkspaceFile()
    @Published var mode = DeviceMode.detect()
    @Published var busy = false
    @Published var progress: Double?
    @Published var message = ""
    @Published var fault: String?
    @Published var preview: WritePreview?
    @Published var opening: OpenBackup?
    @Published var screen = "按键" {
        didSet {if screen != oldValue {state.page=screen;persist()}}
    }
    @Published var firmware = ""
    @Published var recording = false {
        didSet {if !recording {schedule();if returnToGameWhenIdle && !hasWork {releaseWhite()}}}
    }
    @Published var liveEditing = true
    @Published private(set) var applyingLive = false
    private var queued:[Int:LiveEdit]=[:]
    private var timer:Task<Void,Never>?
    let desktopSession=DesktopSession()
    private let workspaceDirectory: URL?
    private let openBoard: @Sendable () throws -> PadBoard
    private var modeTimer: Timer?
    private var foregroundObserver:NSObjectProtocol?
    private var returnToGameWhenIdle=false
    var boardAvailable: Bool { mode.configurable && !busy && !recording }
    var hasWork:Bool { busy || !queued.isEmpty }
    var liveReady:Bool { liveEditing && mode.configurable && state.pending==nil }
    var selected: Int { state.selection }
    var draft: SlotDraft? { state.slots[selected] }

    init(workspaceDirectory: URL? = nil, openBoard: @escaping @Sendable () throws -> PadBoard = { try WhiteConnection.board() }) {
        self.workspaceDirectory=workspaceDirectory
        self.openBoard=openBoard
        do { state = try WorkspaceFile.load(at:workspaceDirectory) } catch { fault = error.localizedDescription }
        if let stored=state.page,["按键","宏","摇杆","扳机","体感","振动","灯效"].contains(stored){screen=stored}
        if let i=CommandLine.arguments.firstIndex(of:"--studio-page"),CommandLine.arguments.indices.contains(i+1) {
            let page=CommandLine.arguments[i+1]
            if ["按键","宏","摇杆","扳机","体感","振动","灯效"].contains(page){screen=page}
        }
        foregroundObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] note in
            guard WhiteConnection.shared.current != nil else{return}
            guard let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,let url=app.bundleURL else{return}
            let category=Bundle(url:url)?.object(forInfoDictionaryKey:"LSApplicationCategoryType") as? String ?? ""
            guard category.hasSuffix("games") || url.path.localizedCaseInsensitiveContains("/steamapps/common/") else{return}
            Task { @MainActor in
                guard let self,WhiteConnection.shared.current != nil else{return}
                if self.hasWork || self.recording {self.returnToGameWhenIdle=true} else {self.releaseWhite()}
            }
        }
        modeTimer = Timer.scheduledTimer(withTimeInterval:2.0,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self, NSApp.isActive, !self.busy else { return }
                let next = DeviceMode.detect()
                if self.mode != next { self.mode = next }
            }
        }
    }
    deinit {
        modeTimer?.invalidate();timer?.cancel()
        if let foregroundObserver {NSWorkspace.shared.notificationCenter.removeObserver(foregroundObserver)}
    }
    func persist() {
        do { try state.save(at:workspaceDirectory) } catch { fault = "保存本地工作副本失败。"+error.localizedDescription }
    }
    func select(_ slot: Int) { guard !busy, !recording else { return }; if slot != selected {desktopSession.stop()}; state.selection=slot; persist() }
    func edit(_ change: (inout PadProfile)throws->Void) {
        guard !busy || applyingLive, var current=draft else { return }
        do {
            let prev = current.image
            try change(&current.image); try current.image.validate()
            if current.image == prev { return }
            desktopSession.stop()
            current.dirty = current.baseline.map { !$0.sameSettings(as:current.image) } ?? true
            if current.image.sameSettings(as:prev) && current.image.desktop != prev.desktop {message="Mac 键鼠动作已保存。"}
            state.slots[selected]=current
            try state.save(at:workspaceDirectory)
            if mode.configurable && liveEditing && (state.pending==nil || applyingLive) &&
                (prev.config != current.image.config || prev.lighting != current.image.lighting) {
                queue(before:prev,after:current.image,lights:prev.lighting != current.image.lighting)
            } else if !mode.configurable || !liveEditing {message="已保存在 Mac 工作副本。"}
        } catch { fault=error.localizedDescription }
    }
    private func start(_ text: String) -> Bool {
        guard !busy, !recording else { return false }
        desktopSession.stop()
        busy=true; message=text; progress=nil; return true
    }
    private func finish() {
        busy=false; progress=nil; mode=DeviceMode.detect();schedule()
        if returnToGameWhenIdle && !hasWork && !recording {releaseWhite()}
    }
    func connectWhite() {
        guard mode == .white, start("正在连接白灯手柄…") else {return}
        Task {
            do {
                try await Task.detached{try WhiteConnection.shared.connect()}.value
                finish();readBoard()
            } catch {finish();message="白灯连接未完成。";fault=error.localizedDescription}
        }
    }
    func releaseWhite() {
        guard !hasWork,!recording else{return}
        returnToGameWhenIdle=false
        WhiteConnection.shared.disconnect();mode=DeviceMode.detect();message="已结束配置，手柄正在交还给游戏。"
    }
    func suspendLive() {
        timer?.cancel();queued.removeAll()
        if !busy {message="接下来的编辑保存在 Mac 工作副本。"}
    }
    func applyCurrentLights() {
        guard let image=draft?.image,mode.configurable,!busy,!recording,state.pending==nil else{return}
        queue(before:image,after:image,lights:true)
    }
    private func queue(before:PadProfile,after:PadProfile,lights:Bool) {
        let slot=selected
        if var work=queued[slot] {work.after=after;work.includeLights=work.includeLights || lights;queued[slot]=work}
        else {queued[slot]=LiveEdit(slot:slot,before:before,after:after,includeLights:lights)}
        if !busy {message="正在同步 \(slot) 号预设…"}
        schedule()
    }
    private func schedule() {
        timer?.cancel()
        guard !busy,!recording,!queued.isEmpty else{return}
        timer=Task { [weak self] in
            do {try await Task.sleep(nanoseconds:320_000_000)} catch {return}
            self?.applyNext()
        }
    }
    private func accept(_ raw:PadProfile,slot:Int,id:String,preserveDraft:Bool) {
        let existing=state.slots[slot]
        let matched=raw.annotated(from:existing?.image)
        if preserveDraft,var draft=existing,!draft.image.sameSettings(as:matched) {
            draft.baseline=matched;draft.boardID=id;draft.dirty=true;state.slots[slot]=draft
        } else {state.slots[slot]=SlotDraft(image:matched,origin:"手柄已同步",baseline:matched,boardID:id,dirty:false)}
    }
    private func applyNext() {
        guard !busy,!recording,let n=queued.keys.sorted().first,let change=queued.removeValue(forKey:n) else{return}
        guard mode.configurable,state.pending==nil else{queued.removeAll();message="编辑已保存在本机，等待连接或核对手柄。";return}
        let owner=state.slots[n]?.boardID
        guard start("正在将改动同步到 \(n) 号预设…") else{return}
        applyingLive=true
        Task {
            do {
                let (identity,raw)=try await Task.detached { [openBoard] in
                    let board=try openBoard()
                    if let owner,board.identity.key != owner {throw StudioError("当前连接的是另一只手柄，请先读取它的预设。")}
                    try board.activateForEditing(n)
                    return (board.identity,try board.readSlot(n))
                }.value
                var expected=raw
                if change.before.config != change.after.config {
                    func mapping(_ a:PadProfile,_ b:PadProfile)->Bool {
                        a.config.prefix(225)==b.config.prefix(225) && a.config.dropFirst(227)==b.config.dropFirst(227)
                    }
                    guard mapping(raw,change.before) || mapping(raw,change.after) else {throw StudioError("板载按键与编辑前的副本不同。草稿已保留，请先读取或预览差异。")}
                    expected.config=change.after.config
                    if !mapping(raw,expected) {let v=raw.config[225]==254 ? UInt8(1):raw.config[225]&+1;expected.config[225]=v;expected.config[226]=v}
                }
                if change.includeLights {
                    expected.lighting.replaceSubrange(2..<9,with:change.after.lighting[2..<9])
                    expected.lighting.replaceSubrange(20..<170,with:change.after.lighting[20..<170])
                }
                expected=expected.annotated(from:change.after)
                if raw.sameSettings(as:expected) {
                    accept(raw,slot:n,id:identity.key,preserveDraft:true);persist()
                    applyingLive=false;finish();message="\(n) 号预设已与手柄核对。";return
                }
                let prior=raw.annotated(from:state.slots[n]?.baseline)
                let plan=WritePreview(slot:n,board:identity.key,before:prior,after:expected,externalChange:false)
                busy=false;confirm(plan,live:true)
            } catch {queued.removeAll();applyingLive=false;finish();message="已保留本地编辑。";fault=error.localizedDescription}
        }
    }
    func readBoard() {
        guard start("正在读取四个板载预设…") else { return }
        Task {
            defer { finish() }
            do {
                let (identity,slots) = try await Task.detached { [openBoard] in
                    let board=try openBoard()
                    return (board.identity,try board.readSlots([1,2,3,4]))
                }.value
                firmware=identity.firmware
                var differences = 0
                for (n,raw) in slots {
                    let last=state.slots[n]
                    let image=raw.annotated(from:last?.boardID==nil || last?.boardID==identity.key ? last?.image:nil)
                    if let previous=state.slots[n], previous.dirty, !previous.image.sameSettings(as:image) {
                        var keep=previous; keep.baseline=image; keep.boardID=identity.key
                        state.slots[n]=keep; differences+=1
                    } else {
                        state.slots[n]=SlotDraft(image:image,origin:"手柄读取",baseline:image,boardID:identity.key,dirty:false)
                    }
                }
                message = differences == 0 ? "四个板载预设已读回。" : "已读取四个预设，保留了 \(differences) 个与手柄不同的本地草稿。"
                if let pending=state.pending, pending.id==identity.key, let actual=slots[pending.slot] {
                    if actual.sameSettings(as:pending.expected) {
                        state.pending=nil; message="已从手柄核对 \(pending.slot) 号预设，按键、宏和灯效数据一致。"
                    } else { message="\(pending.slot) 号预设与上次写入内容有差异。可预览后重新写入，或采用手柄版本。" }
                }
                persist()
            } catch { message="读取未完成。"; fault=error.localizedDescription }
        }
    }
    func adoptHardware() {
        guard !busy, let item=draft, let actual=item.baseline else { return }
        do {
            _ = try WorkspaceFile.backup([selected:item.image],prefix:"保留草稿",in:workspaceDirectory)
            var next=state
            next.slots[selected]=SlotDraft(image:actual,origin:"手柄读取",baseline:actual,boardID:item.boardID,dirty:false)
            if next.pending?.slot==selected && next.pending?.id==item.boardID { next.pending=nil }
            try next.save(at:workspaceDirectory);state=next
            message="已采用最近读回的手柄版本。替换前的草稿已存进配置库。"
        } catch { fault=error.localizedDescription }
    }
    func prepareWrite() {
        guard let wanted=draft, start("正在核对目标预设…") else { return }
        let n=selected
        Task {
            defer { finish() }
            do {
                let (identity,raw) = try await Task.detached { [openBoard] in
                    let board=try openBoard()
                    guard let p=try board.readSlots([n])[n] else { throw StudioError("未读到目标预设。") }
                    return (board.identity,p)
                }.value
                firmware=identity.firmware
                let actual=raw.annotated(from:wanted.baseline)
                if wanted.image.sameSettings(as:actual) {
                    let matched=raw.annotated(from:wanted.image)
                    state.slots[n]=SlotDraft(image:matched,origin:"手柄已核对",baseline:matched,boardID:identity.key,dirty:false)
                    if state.pending?.id==identity.key && state.pending?.slot==n { state.pending=nil }
                    persist(); message="\(n) 号预设与手柄一致。"; return
                }
                if let p=state.pending, p.slot != n || p.id != identity.key {
                    throw StudioError("请先读取并核对上次写入的 \(p.slot) 号预设。")
                }
                var expected=wanted.image
                if expected.config != actual.config || expected.lighting != actual.lighting {
                    var v=UInt8.random(in:1...254)
                    if actual.config[225]==v && actual.config[226]==v { v = v==254 ? 1 : v+1 }
                    expected.config[225]=v; expected.config[226]=v
                }
                preview=WritePreview(slot:n,board:identity.key,before:actual,after:expected,
                                     externalChange:(wanted.boardID != nil && wanted.boardID != identity.key) || (wanted.baseline.map { $0.config != actual.config || $0.lighting != actual.lighting } ?? false))
                message=""
            } catch { message="写入尚未开始。"; fault=error.localizedDescription }
        }
    }
    func confirm(_ plan: WritePreview,live:Bool=false) {
        preview=nil
        guard start("正在备份 \(plan.slot) 号预设…") else { return }
        Task { [self] in
            defer { applyingLive=false;finish() }
            var beganIO=false
            let priorPending=state.pending
            do {
                let backup=try WorkspaceFile.backup([plan.slot:plan.before],prefix:"写入前-位置\(plan.slot)",in:workspaceDirectory)
                state.pending=PendingWrite(id:plan.board,slot:plan.slot,expected:plan.after,backupName:backup.lastPathComponent)
                try state.save(at:workspaceDirectory)
                message="正在写入 \(plan.slot) 号预设…"; progress=0
                let report: @Sendable (Double)->Void = { [weak self] fraction in
                    Task { @MainActor in if self?.busy==true { self?.progress=fraction } }
                }
                let result = try await Task.detached { [openBoard] () throws -> (Bool,PadProfile?) in
                    let board=try openBoard()
                    guard board.identity.key==plan.board else { throw StudioError("连接的手柄已改变。请重新预览。") }
                    try board.activateForEditing(plan.slot)
                    let fresh=try board.readSlot(plan.slot)
                    guard fresh.config==plan.before.config, fresh.lighting==plan.before.lighting else { try? board.restoreCursor(); throw StudioError("预览后板载预设已改变，请重新读取并预览。") }
                    do {
                        let committed = try board.program(slot:plan.slot,current:fresh,expected:plan.after,progress:report)
                        if !committed { return (true,nil) }
                    } catch { return (false,nil) }
                    // Some receivers pause after the flash transfer. Preserve a pending verification across reconnects.
                    var back: PadProfile?
                    do { back=try board.readSlot(plan.slot); if !live {try board.restoreCursor()} } catch { return (true,nil) }
                    return (true,back)
                }.value
                beganIO=true
                if let back=result.1, back.sameSettings(as:plan.after) {
                    let matched=back.annotated(from:plan.after)
                    accept(matched,slot:plan.slot,id:plan.board,preserveDraft:live)
                    state.pending=nil; message="\(plan.slot) 号预设写入成功，已逐字节核对设置。"
                } else if result.0 && result.1==nil {
                    message="数据包已接收，存储结果待核对。重新连接后点「读取手柄」。"
                } else if result.0 {
                    message="手柄回读与草稿不同。已保留草稿和写入前备份，请重新读取。"
                } else {
                    message="传输中断，已保留草稿和写入前备份。重新连接后点「读取手柄」。"
                }
                if state.pending != nil {queued.removeAll()}
                try state.save(at:workspaceDirectory)
            } catch {
                queued.removeAll()
                if !beganIO { state.pending=priorPending; try? state.save(at:workspaceDirectory) }
                message="此次写入未完成。"; fault=error.localizedDescription
            }
        }
    }
    func openFile(_ url: URL) {
        guard start("正在检查归档…") else { return }
        queued.removeAll();timer?.cancel()
        Task {
            do {
                let choices=try await Task.detached { try ImportFile.load(url) }.value
                finish()
                if choices.count==1 { use(choices[0]) }
                else { opening=OpenBackup(choices:choices); message="" }
            } catch { finish(); message=""; fault=error.localizedDescription }
        }
    }
    func use(_ choice: ImportChoice) {
        opening=nil
        desktopSession.stop()
        do {
            let previous=state.slots.filter { old in
                guard let replacement=choice.slots[old.key] else { return false }
                return old.value.dirty && old.value.image != replacement
            }.mapValues(\.image)
            if !previous.isEmpty { _=try WorkspaceFile.backup(previous,prefix:"导入前-草稿",in:workspaceDirectory) }
            var next=state
            for (n,image) in choice.slots {
                let old=state.slots[n]
                next.slots[n]=SlotDraft(image:image,origin:"文件副本",baseline:old?.baseline,boardID:old?.boardID,
                                         dirty:old?.baseline.map { !$0.sameSettings(as:image) } ?? true)
            }
            if choice.slots.count==1, let n=choice.slots.keys.first { next.selection=n }
            else if next.slots[next.selection]==nil { next.selection=choice.slots.keys.min() ?? 1 }
            try next.save(at:workspaceDirectory);state=next; message="归档已打开为本地工作副本。"
        } catch { fault=error.localizedDescription }
    }
    func chooseFile(library: Bool=false) {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"v4backup") ?? .data,.zip]
        panel.canChooseDirectories=false; panel.allowsMultipleSelection=false
        if library { panel.directoryURL=try? WorkspaceFile.library() }
        if panel.runModal() == .OK, let url=panel.url { openFile(url) }
    }
    func export(onlySelected: Bool=false) {
        let images = onlySelected ? state.slots.filter{$0.key==selected}.mapValues(\.image) : state.slots.mapValues(\.image)
        guard !images.isEmpty else { return }
        let panel=NSSavePanel(); panel.allowedContentTypes=[UTType(filenameExtension:"v4backup") ?? .data]
        panel.nameFieldStringValue=onlySelected ? "\(draft?.image.name ?? "预设")-\(selected).v4backup" : "黑武士4-板载预设.v4backup"
        if panel.runModal() == .OK, let url=panel.url {
            do { try PresetArchive(images).save(url); message="已导出 \(images.count) 个本地工作副本。" } catch {fault=error.localizedDescription}
        }
    }
    func backupHardware() {
        guard start("正在为四个板载预设建立备份…") else { return }
        let local=state.slots
        Task {
            defer { finish() }
            do {
                let url=try await Task.detached { [openBoard,workspaceDirectory] in
                    let board=try openBoard()
                    let raw=try board.readSlots([1,2,3,4])
                    var annotated=raw
                    for (n,image) in raw where local[n]?.boardID == board.identity.key {
                        annotated[n]=image.annotated(from:local[n]?.image)
                    }
                    return try WorkspaceFile.backup(annotated,prefix:"手柄全备份",in:workspaceDirectory)
                }.value
                message="四个板载预设已备份到配置库。"; NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch { message="备份未完成。"; fault=error.localizedDescription }
        }
    }
    func copySelected(to slot:Int) {
        guard !busy, !recording, slot != selected, let image=draft?.image else{return}
        use(ImportChoice(title:"预设副本",slots:[slot:image]))
        message="已复制到 \(slot) 号草稿。写入手柄前可以继续编辑。"
    }
}
