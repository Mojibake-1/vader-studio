import Foundation
import Darwin

final class WhitePipe: @unchecked Sendable {
    private let lock=NSLock()
    private var fd: Int32
    var valid: Bool { lock.lock();defer{lock.unlock()};return fd>=0 }

    init() throws {
        guard let url=Bundle.main.url(forAuxiliaryExecutable:"VaderUSB") else {throw StudioError("白灯连接组件缺失，请重新打开完整的应用。")}
        var status:Int32=0
        fd=fd_white_authorize(url.path,&status)
        guard fd>=0 else {throw StudioError(status == -60006 ? "已取消白灯连接。":"macOS 未授予白灯接口访问权限（\(status)）。")}
        var reply=[UInt8](repeating:0,count:65)
        guard fd_white_exchange(fd,nil,&reply,14000)==0, reply[0]==1 else {
            let message=[1:"没有找到唯一一只白灯黑武士 4 Pro。",2:"无法打开飞智 USB 设备。",3:"macOS 未能交出手柄接口。",4:"无法打开手柄的游戏接口。",5:"这只接收器未提供兼容的白灯配置端点。"]
            Darwin.close(fd);fd = -1
            throw StudioError((message[Int(reply[1])] ?? "白灯连接未完成。")+" 也可以长按 FN＋A 使用蓝灯配置。")
        }
    }
    deinit { disconnect() }
    func disconnect() {
        lock.lock();defer{lock.unlock()}
        if fd>=0 { _=shutdown(fd,SHUT_RDWR);Darwin.close(fd);fd = -1 }
    }
    func call(_ op:UInt8, ms:Int=0, packet:[UInt8]=[]) throws -> [UInt8] {
        var req=[UInt8](repeating:0,count:18)
        req[0]=op;let timeout=max(0,min(6000,ms));req[1]=UInt8(timeout&255);req[2]=UInt8(timeout>>8)
        if !packet.isEmpty {
            guard packet.count==15 else{throw StudioError("白灯指令长度异常。")}
            req.replaceSubrange(3..<18,with:packet)
        }
        lock.lock();defer{lock.unlock()}
        var out=[UInt8](repeating:0,count:65)
        guard fd>=0, fd_white_exchange(fd,&req,&out,Int32(max(5000,timeout+1500)))==0, out[0]<=64 else {
            if fd>=0 {_=shutdown(fd,SHUT_RDWR);Darwin.close(fd);fd = -1}
            throw StudioError("白灯配置连接已断开。可以重新点击「连接手柄」。")
        }
        return Array(out[1..<1+Int(out[0])])
    }
}

enum XInputFrames {
    static func request(_ local:[UInt8], nonce:UInt8, checksummed:Bool=true) throws -> [UInt8] {
        guard local.count>=3,local[0]==5 else{throw StudioError("无效的手柄请求。")}
        var data:[UInt8]
        switch local[1] {
        case 0xec: data=[0x10,nonce]
        case 0xeb where local[2]==0xa0: data=[0x20]
        case 0xeb,0xe5: data=[local[1]==0xeb ? 0x21 : 0x26,local[2]]
        case 0xea where local.count>=5: data=[0x23,0,local[2],0xa0,local[4]]
        case 0xe7 where local.count>=4: data=[0x28,0,local[3],0xa0,local[2]]
        case 0x22,0x33:
            guard local.count==14 else {throw StudioError("无效的白灯数据包。")}
            data=[local[1]==0x22 ? 0x24 : 0x29]+Array(local[2..<14])
        case 0x50 where local[2]==3 && local.count>=5: data=[0x50,3,local[4],local[3]]
        case 0x50 where local[2]==5 && local.count>=4: data=[0x50,5,local[3]]
        default: throw StudioError("这条操作不适用于白灯配置。")
        }
        var result=[UInt8](repeating:0,count:15);result[0]=0xa5
        result.replaceSubrange(1..<1+data.count,with:data)
        if checksummed {result[14]=result.prefix(14).reduce(0,&+)}
        return result
    }
    static func reply(_ raw:[UInt8],sent:[UInt8]?) throws -> [UInt8]? {
        guard raw.count>=27, raw[14]==0xa5 || raw[14]==0x5a else{return nil}
        var result=[UInt8](repeating:0,count:32);result[0]=4;result[1]=255;result[2]=240
        switch raw[15] {
        case 0x10:
            result[3]=raw[16];result.replaceSubrange(5..<9,with:raw[17..<21]);result[9]=raw[21];result[10]=raw[22];result[15]=0xec
        case 0x20:
            guard raw[16]<4 else{return nil}
            result[3]=0xaa;result[4]=0xac;result[5]=raw[16];result[6]=0xa0
        case 0x22,0x27:
            result[15]=raw[15]==0x22 ? 0xeb:0xe5;result[3]=raw[16];result.replaceSubrange(5..<15,with:raw[17..<27])
        case 0x23,0x28:
            guard sent?.count==15,sent?[1]==raw[15] else{return nil}
            result[3]=255;result[15]=raw[15]==0x23 ? 0xea:0xe7
        case 0x24,0x29:
            guard let sent,sent.count==15,sent[1]==raw[15],Int(raw[16])==Int(sent[13])+1 else{return nil}
            guard raw[17..<27].elementsEqual(sent[2..<12]) else{throw StudioError("手柄确认的白灯数据包内容不同，请重新读取。")}
            result[3]=raw[16];result[15]=raw[15]==0x24 ? 0x22:0x33
        case 0x50:result[3]=0x50;result[4]=raw[16];result[5]=raw[17]
        default:return nil
        }
        return result
    }
}

final class WhiteReports:ReportChannel {
    let pipe:WhitePipe
    let checksummed:Bool
    private var nonce:UInt8=0
    private var last:[UInt8]?
    init(_ pipe:WhitePipe,checksummed:Bool=true){self.pipe=pipe;self.checksummed=checksummed}
    func flush(){_=try? pipe.call(3)}
    func send(_ bytes:[UInt8])throws {
        nonce &+= 1
        let frame=try XInputFrames.request(bytes,nonce:nonce,checksummed:checksummed)
        _=try pipe.call(1,packet:frame);last=frame
    }
    func read(ms:Int)throws->[UInt8]? {
        let until=ProcessInfo.processInfo.systemUptime+Double(ms)/1000
        while true {
            let left=Int((until-ProcessInfo.processInfo.systemUptime)*1000)
            guard left>0 else{return nil}
            let raw=try pipe.call(2,ms:left)
            if raw.isEmpty{return nil}
            if let data=try XInputFrames.reply(raw,sent:last){return data}
        }
    }
}

final class WhiteConnection: @unchecked Sendable {
    static let shared=WhiteConnection()
    private let lock=NSLock()
    private var active:WhitePipe?
    private var checksummed=true
    var current:WhitePipe? {lock.lock();defer{lock.unlock()};return active?.valid==true ? active:nil}
    func connect() throws {
        let link=try WhitePipe()
        var summed=true
        do { _=try PadBoard(WhiteReports(link)) }
        catch {
            guard link.valid else {throw error}
            // Classic revisions also use zero-padded requests. Select a dialect using only identity and slot queries.
            summed=false;_=try PadBoard(WhiteReports(link,checksummed:false))
        }
        lock.lock();active=link;checksummed=summed;lock.unlock()
    }
    func disconnect(){lock.lock();let previous=active;active=nil;lock.unlock();previous?.disconnect()}
    private func channel()->WhiteReports? {
        lock.lock();defer{lock.unlock()}
        guard let active,active.valid else{return nil}
        return WhiteReports(active,checksummed:checksummed)
    }
    static func board()throws->PadBoard {
        if let white=shared.channel() {return try PadBoard(white)}
        return try PadBoard(USBReports())
    }
}
