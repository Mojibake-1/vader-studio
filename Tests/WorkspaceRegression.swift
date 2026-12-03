import AppKit

@main enum WorkspaceRegression {
    @MainActor static func settled(_ app: StudioModel) async throws {
        let deadline=ProcessInfo.processInfo.systemUptime+10
        while app.busy && ProcessInfo.processInfo.systemUptime<deadline { try await Task.sleep(nanoseconds:5_000_000) }
        guard !app.busy else { throw StudioError("UI operation did not finish") }
    }
    static func check(_ ok: Bool, _ detail: String) throws {
        guard ok else { throw StudioError("FAIL "+detail) }
        print("PASS "+detail)
    }
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let fixture=URL(fileURLWithPath:CommandLine.arguments[1]), images=try ImportFile.load(fixture)[0].slots
        let fm=FileManager.default, dir=fm.temporaryDirectory.appendingPathComponent("VaderStudio-Test-"+UUID().uuidString)
        defer {try? fm.removeItem(at:dir)}
        let link=TestLink(images)
        let create: @Sendable () throws -> PadBoard = { try PadBoard(link,settle:{_ in}) }
        let app=StudioModel(workspaceDirectory:dir,openBoard:create)
        app.liveEditing=false
        app.openFile(fixture);try await settled(app)
        try check(app.fault==nil && app.state.slots.count==4 && link.writes==0,"opening a document populates all four offline slots")
        app.readBoard();try await settled(app)
        let raw=images[3]!
        try check(app.draft?.baseline==raw && app.draft?.dirty==false,"identical board and file become a verified working copy")
        app.edit {try $0.mapKey(19,to:4)}
        guard let desired=app.draft?.image else {throw StudioError("missing draft")}
        let damaged=dir.appendingPathComponent("damaged.v4backup")
        try Data("{}".utf8).write(to:damaged)
        app.openFile(damaged);try await settled(app)
        try check(app.fault != nil && app.draft?.image==desired && (try WorkspaceFile.load(at:dir)).slots[3]?.image==desired,"a damaged import preserves both in-memory and saved drafts")
        app.fault=nil
        app.readBoard();try await settled(app)
        try check(app.draft?.image==desired && app.draft?.baseline==raw && app.draft?.dirty==true,"reading hardware preserves conflicting local edits")
        app.prepareWrite();try await settled(app)
        guard let plan=app.preview else { throw StudioError("missing preview") }
        try check(link.writes==0 && plan.slot==3 && plan.before==raw,"preview reads the selected target before any write")
        link.dropIndex=7
        app.confirm(plan);try await settled(app)
        let interrupted=try WorkspaceFile.load(at:dir)
        guard let pending=interrupted.pending else {throw StudioError("interrupted operation was not persisted")}
        let backup=try WorkspaceFile.library(in:dir).appendingPathComponent(pending.backupName)
        try check(try ImportFile.load(backup)[0].slots==[3:raw] && interrupted.slots[3]?.image==desired && link.saves==0,"interrupted write keeps a validated pre-write backup, pending record and edited draft")
        link.dropIndex=nil
        let resumed=StudioModel(workspaceDirectory:dir,openBoard:create)
        resumed.liveEditing=false
        try check(resumed.state.pending?.expected==plan.after,"relaunch restores pending verification")
        resumed.readBoard();try await settled(resumed)
        try check(resumed.state.pending != nil && resumed.draft?.dirty==true,"a different readback cannot clear pending")
        resumed.prepareWrite();try await settled(resumed)
        guard let retry=resumed.preview else {throw StudioError("missing retry plan")}
        link.silentCommit=true
        resumed.confirm(retry);try await settled(resumed)
        try check(resumed.state.pending != nil && resumed.draft?.dirty==true && link.saves==1,"a missing flash acknowledgment defers confirmation until the next read")
        link.silentCommit=false
        resumed.readBoard();try await settled(resumed)
        try check(resumed.state.pending==nil && resumed.draft?.dirty==false && resumed.draft!.image.sameSettings(as:desired),"readback after reopening the device verifies and clears pending")
        resumed.edit {try $0.rename("测试")}
        resumed.prepareWrite();try await settled(resumed)
        guard let stale=resumed.preview else {throw StudioError("missing stale preview")}
        try link.board[3]!.rename("外部变更")
        let writes=link.writes
        resumed.confirm(stale);try await settled(resumed)
        try check(link.writes==writes && resumed.state.pending==nil && resumed.fault != nil,"a change between preview and confirmation prevents transmission")
        resumed.fault=nil
        resumed.prepareWrite();try await settled(resumed)
        guard let current=resumed.preview else {throw StudioError("missing fresh preview")}
        resumed.confirm(current);try await settled(resumed)
        try check(resumed.fault==nil && resumed.state.pending==nil && resumed.draft?.dirty==false && resumed.draft?.image.name=="测试" && link.saves==2,"acknowledged write and matching readback complete normally")
        try check((1...4).filter{$0 != 3}.allSatisfy{link.board[$0]==images[$0]},"full workflow leaves the other three slots byte-identical")
        let blockedDir=dir.appendingPathComponent("backup-unavailable")
        try fm.createDirectory(at:blockedDir,withIntermediateDirectories:true)
        try Data().write(to:blockedDir.appendingPathComponent("Backups"))
        let blocked=StudioModel(workspaceDirectory:blockedDir,openBoard:create)
        let previousWrites=link.writes
        blocked.confirm(current);try await settled(blocked)
        try check(blocked.fault != nil && blocked.state.pending==nil && link.writes==previousWrites,"storage failure before a backup prevents writing to the controller")
        let livePad=TestLink(images)
        let live=StudioModel(workspaceDirectory:dir.appendingPathComponent("live"),openBoard:{try PadBoard(livePad,settle:{_ in})})
        live.liveEditing=false
        live.openFile(fixture);try await settled(live)
        live.edit{try $0.rename("离线草稿")}
        live.liveEditing=true;live.mode = .blue
        live.edit{$0.setLightPreset(5)};live.edit{$0.setLightPreset(6)}
        try await Task.sleep(nanoseconds:370_000_000);try await settled(live)
        try check(live.fault==nil && livePad.saves==1 && livePad.board[3]!.lighting[8]==6 && livePad.board[3]!.lighting[20..<170].allSatisfy{$0==0},"rapid light edits coalesce into one verified save with the V strip switched off")
        try check(livePad.board[3]!.config==raw.config && livePad.cursor==3 && live.draft?.image.name=="离线草稿" && live.draft?.dirty==true,"live lighting activates its slot, preserves all 840 mapping bytes and keeps unrelated offline edits")
        try check((1...4).filter{$0 != 3}.allSatisfy{livePad.board[$0]==images[$0]},"live edit only updates its target preset")
        live.mode = .missing
        let count=livePad.writes
        live.edit{$0.setLightPreset(1)}
        try await Task.sleep(nanoseconds:370_000_000)
        try check(livePad.writes==count && live.draft?.image.lighting[8]==1,"a disconnected edit remains local")
    }
}
