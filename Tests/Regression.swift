import Foundation

@main enum Regression {
    static func check(_ ok:Bool,_ label:String)throws{
        guard ok else {throw StudioError("FAIL "+label)}
        print("PASS "+label)
    }
    static func mustFail(_ label:String,_ action:()throws->Void)throws{
        do{try action()}catch{print("PASS "+label);return}
        throw StudioError("FAIL "+label)
    }
    static func main()throws{
        let path=URL(fileURLWithPath:CommandLine.arguments[1])
        let images=try ImportFile.load(path)[0].slots
        try check(images.count==4,"four PC presets")
        let raw=images[3]!
        let bank=try raw.readMacros()
        try check(raw.name=="丝之歌" && bank.map(\.trigger)==[18,19] && bank.allSatisfy{$0.steps.count==6},"six-step macros on M1 and M2")
        try check(bank[0].steps.map(\.key)==[1,2,7,7,2,1] && bank[1].steps.map(\.key)==[3,2,7,7,2,3],"right-down and left-down sequence")
        let whiteRead=try XInputFrames.request([5,0xe5,2],nonce:0)
        try check(Array(whiteRead.prefix(3))==[0xa5,0x26,2] && whiteRead[14]==whiteRead.prefix(14).reduce(0,&+),"white USB lighting read includes slot and checksum")
        let padded=try XInputFrames.request([5,0xeb,0xa0],nonce:0,checksummed:false)
        try check(padded.count==15 && padded[0]==0xa5 && padded[1]==0x20 && padded.dropFirst(2).allSatisfy{$0==0},"zero-trailer white firmware uses read-only slot queries for handshake")
        var echo=[UInt8](repeating:0,count:64);echo[14]=0xa5;echo[15]=0x27;echo[16]=7
        let ten=Array(UInt8(20)...UInt8(29))
        echo.replaceSubrange(17..<27,with:ten)
        let parsed=try XInputFrames.reply(echo,sent:whiteRead)!
        try check(parsed[3]==7 && parsed[15]==0xe5 && Array(parsed[5..<15])==ten,"white reply translates indexed LED data without byte changes")
        let chunk=try XInputFrames.request([5,0x33]+ten+[0xa0,7],nonce:0)
        echo[15]=0x29;echo[16]=8
        try check(try XInputFrames.reply(echo,sent:chunk)?[3]==8,"white write verifies one-based acknowledgment and echoed bytes")
        echo[19]^=1
        try mustFail("white acknowledgment with wrong echoed content is rejected"){_=try XInputFrames.reply(echo,sent:chunk)}
        try mustFail("short white write is rejected"){_=try XInputFrames.request([5,0x22,1],nonce:0)}
        for record in images.values { var q=record;try q.rename(q.name);try q.setMacros(q.readMacros());try check(q==record,"unchanged round trip "+q.name) }
        var altered=raw
        try altered.mapKey(19,to:4)
        try check(altered.target(19)==4 && altered.target(18)==32 && (try altered.readMacros()).map(\.trigger)==[18],"remap one paddle while preserving the other macro")
        try altered.turbo(19,mode:1,rate:12)
        try check(altered.config[71]==1 && altered.config[72]==12,"per-key turbo")
        try altered.rename("宏测试")
        try check(altered.name=="宏测试","UTF-16 slot name")
        let chord=DesktopAction(kind:.key,code:7,modifiers:8)
        var withChord=raw
        try withChord.setDesktop(19,chord)
        try check(withChord.target(19)==254 && withChord.desktop?[19]?.label=="⌘X" && (try withChord.readMacros()).map(\.trigger)==[18],"Mac keyboard chord replaces only the selected paddle")
        let roundtrip=try JSONDecoder().decode(PresetArchive.self,from:JSONEncoder().encode(PresetArchive([3:withChord]))).validated()
        try check(roundtrip[3]==withChord,"Mac keyboard bindings survive archive export and import")
        var onBoard=withChord;onBoard.desktop=nil
        try check(onBoard.sameSettings(as:withChord) && onBoard.digest != withChord.digest && onBoard.annotated(from:withChord)==withChord,"board readback preserves host-only bindings from its working copy")
        try withChord.mapKey(19,to:7)
        try check(withChord.desktop==nil && withChord.target(19)==7,"switching back to a gamepad action clears its Mac binding")
        withChord.desktop=[19:chord]
        try mustFail("conflicting host and firmware assignments rejected"){try withChord.validate()}
        for preset in 1...6 {
            var lit=raw
            lit.setLightPreset(preset)
            try check(lit.config==raw.config && lit.lighting[8]==UInt8(preset) && lit.lighting[2]==(preset==4 ? 1:0) && lit.lighting[4]==[4,1,5,1,0,0][preset-1] && lit.lighting.dropFirst(170)==raw.lighting.dropFirst(170),"lighting preset \(preset) encodes frames without disturbing unused zones")
            if preset==6 {try check(lit.lighting[20..<170].allSatisfy{$0==0},"off writes all visible RGB channels to zero")}
        }
        try mustFail("oversized title blocked"){try altered.rename("123456789")}
        var invalid=bank
        invalid[0].steps[1].ms=13
        try mustFail("invalid time rejected"){try altered.setMacros(invalid)}
        invalid=bank;invalid[0].steps=Array(repeating:MacroStep(ms:0,key:7,event:1),count:132)
        try mustFail("combined bank capacity checked"){try altered.setMacros(invalid)}
        var broken=raw;broken.config[232]=255
        try mustFail("malformed record offset rejected"){try broken.validate()}
        let a=PresetArchive(images), temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("v4backup")
        defer{try? FileManager.default.removeItem(at:temp)}
        try a.save(temp);try check((try ImportFile.load(temp)[0].slots)==images,"export and re-import are byte-exact")
        var object=try JSONSerialization.jsonObject(with:Data(contentsOf:temp)) as! [String:Any]
        var rec=object["records"] as! [[String:Any]];rec[0]["sha256"]="00";object["records"]=rec
        try JSONSerialization.data(withJSONObject:object).write(to:temp)
        try mustFail("checksum rejects damaged backup"){_=try ImportFile.load(temp)}
        if CommandLine.arguments.count>2 {
            let v=try ImportFile.load(URL(fileURLWithPath:CommandLine.arguments[2]))
            try check(v.count==2 && v[0].slots[3]!.sameSettings(as:raw) && v[1].slots[3]!.name=="格斗游戏配置","old ZIP imports both original and Silksong variants")
        }
        let channel=TestLink(images),board=try PadBoard(channel,settle:{_ in})
        channel.simulateOneLostParcel=true
        try check(try board.readSlots([1,2,3,4])==images && channel.cursor==3,"unordered reports, a lost packet and restoring the original cursor")
        let fresh=try board.readSlot(3)
        altered.config[225]=0x2b;altered.config[226]=0x6c
        altered.lighting[6]=40
        try board.program(slot:3,current:fresh,expected:altered){_ in}
        try check(channel.saves==1 && channel.writes==134 && channel.sentVersion==[0x6c,0x2b],"84 config and 50 lighting parcels, acknowledgments and commit checksum")
        try check(try board.readSlot(3)==altered && channel.board[1]==images[1] && channel.board[2]==images[2] && channel.board[4]==images[4],"readback matches and other slots remain intact")
        let brokenLink=TestLink(images),b=try PadBoard(brokenLink,settle:{_ in});_=try b.readSlot(3);brokenLink.dropIndex=12
        try mustFail("unplug during write does not report success"){try b.program(slot:3,current:raw,expected:altered){_ in}}
        try check(brokenLink.saves==0,"no flash commit after an interrupted transfer")
        let missing=TestLink(images),m=try PadBoard(missing,settle:{_ in});missing.truncate=true
        try mustFail("persistently incomplete USB reads rejected"){_=try m.readSlot(2)}
    }
}
