import Foundation

final class TestLink: ReportChannel {
    var board: [Int:PadProfile], cursor=3
    var staged: [Int:[UInt8]]=[:]
    var responses: [[UInt8]]=[]
    var writingLight=false, target=0, count=0, writes=0, saves=0
    var dropIndex: Int?, truncate=false, simulateOneLostParcel=false, silentCommit=false
    var sentVersion: [UInt8]=[]
    init(_ input:[Int:PadProfile]) {board=input}
    func flush(){responses=[]}
    func frame()->[UInt8]{var b=[UInt8](repeating:0,count:32);b[0]=4;b[1]=255;b[2]=240;return b}
    func read(ms:Int)throws->[UInt8]? {responses.isEmpty ? nil : responses.removeFirst()}
    func send(_ bytes:[UInt8])throws {
        var reply=frame()
        switch bytes[1] {
        case 0xec:
            reply[3]=85;reply[5]=1;reply[6]=2;reply[7]=3;reply[8]=4;reply[9]=0x33;reply[10]=0x69;reply[15]=0xec
        case 0xeb where bytes[2]==0xa0:
            reply[3]=0xaa;reply[4]=0xac;reply[5]=UInt8(cursor-1);reply[6]=0xa0
        case 0xeb,0xe5:
            cursor=Int(bytes[2])+1;guard let image=board[cursor] else {throw StudioError("slot")}
            let data=bytes[1]==0xeb ? image.config : image.lighting
            for i in (0..<(data.count/10)).reversed() {
                if truncate && i==10 {continue}
                if simulateOneLostParcel && i==3 {simulateOneLostParcel=false;continue}
                var r=frame();r[3]=UInt8(i);r[15]=bytes[1];r.replaceSubrange(5..<15,with:data[i*10..<(i+1)*10]);responses.append(r)
            }
            return
        case 0xea,0xe7:
            writingLight=bytes[1]==0xe7; count=Int(bytes[writingLight ? 3:2])
            target=Int(bytes[writingLight ? 2:4])+1;staged=[:];reply[3]=255;reply[15]=bytes[1]
        case 0x22,0x33:
            let i=Int(bytes[13])
            if i==dropIndex {throw StudioError("unplug")}
            guard bytes.count==14, bytes[12]==0xa0, (bytes[1]==0x33)==writingLight else {throw StudioError("packet")}
            staged[i]=Array(bytes[2..<12]);writes+=1
            if staged.count==count {
                let data=(0..<count).reduce(into:Data()){$0.append(contentsOf:staged[$1]!)}
                if writingLight {board[target]!.lighting=data} else {board[target]!.config=data}
            }
            reply[3]=UInt8(i+1);reply[15]=bytes[1]
        case 0x50 where bytes[2]==5:
            guard bytes[3]<4 else {throw StudioError("invalid slot switch")}
            cursor=Int(bytes[3])+1;reply[3]=0x50;reply[4]=5
        case 0x50:
            guard bytes[2]==3, bytes[5]==bytes[0..<5].reduce(0,&+) else {throw StudioError("checksum")}
            sentVersion=Array(bytes[3...4]);saves+=1
            if silentCommit {return}
            reply[3]=0x50;reply[4]=3;reply[5]=1
        default:throw StudioError("unexpected command")
        }
        responses.append(reply)
    }
}
