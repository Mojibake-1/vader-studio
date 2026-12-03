import Foundation
import CryptoKit

protocol ReportChannel: AnyObject {
    func flush()
    func send(_ bytes: [UInt8]) throws
    func read(ms: Int) throws -> [UInt8]?
}
final class USBReports: ReportChannel {
    let handle: OpaquePointer
    init(mode: Int32 = 2, recording: Bool = false) throws {
        guard let ref = fd_open(mode,recording ? 1 : 0) else {
            throw StudioError(mode == 2 ? "请连接一只黑武士 4 Pro，在 PC 档长按 FN＋A，见到蓝灯后重试。" : "未找到可读取的白灯手柄。")
        }
        handle = ref
    }
    deinit { fd_close(handle) }
    func flush() { fd_drain(handle) }
    func send(_ bytes: [UInt8]) throws {
        let result = bytes.withUnsafeBufferPointer { fd_send(handle,$0.baseAddress,Int32($0.count)) }
        guard result == 0 else { throw StudioError("手柄连接中断，指令未发出。") }
    }
    func read(ms: Int) throws -> [UInt8]? {
        var bytes = [UInt8](repeating:0,count:64)
        let n = fd_receive(handle,&bytes,64,Int32(ms))
        guard n >= 0 else { throw StudioError("手柄连接已断开或报告队列溢出。") }
        return n == 0 ? nil : Array(bytes.prefix(Int(n)))
    }
}

struct BoardIdentity: Equatable {
    var key: String
    var firmware: String
    var cursor: Int
}

enum DeviceMode: Equatable {
    case missing, white, whiteEditing, blue, multiple
    var configurable: Bool { self == .blue || self == .whiteEditing }
    var canRecord: Bool { configurable || self == .white }
    static func detect() -> Self {
        if WhiteConnection.shared.current != nil {return .whiteEditing}
        let white = fd_count(1), blue = fd_count(2)
        if white + blue > 1 { return .multiple }
        if blue == 1 { return .blue }
        return white == 1 ? .white : .missing
    }
    var label: String {
        switch self { case .blue:return "蓝灯 · 已连接"; case .white:return "白灯 · 游戏模式"; case .whiteEditing:return "白灯 · 已连接"; case .missing:return "未连接"; case .multiple:return "已连接多只手柄" }
    }
}

final class PadBoard {
    let link: ReportChannel
    private(set) var identity: BoardIdentity
    private var cursor: Int
    private let settle: (Double)->Void
    init(_ channel: ReportChannel, settle: @escaping (Double)->Void = {Thread.sleep(forTimeInterval:$0)}) throws {
        link = channel; self.settle = settle; cursor = 0
        identity = BoardIdentity(key:"",firmware:"",cursor:0)
        // Alternate two read-only commands. This firmware may suppress a reply identical to the last reply.
        var slot = try queryCursor()
        var info = try heartbeat()
        if slot == nil { slot = try queryCursor() }
        if info == nil { info = try heartbeat() }
        guard let original = slot, let r = info else { throw StudioError("已看到蓝灯接口，但手柄尚未回答。轻按一个按键唤醒后，重新读取。") }
        guard [85,91,105].contains(r[3]) else { throw StudioError("设备型号不属于受支持的黑武士 4 Pro。") }
        let token = SHA256.hash(data:Data([r[3]] + r[5...8])).prefix(10).map { String(format:"%02x",$0) }.joined()
        let firmware = [r[10] >> 4, r[10] & 15, r[9] >> 4, r[9] & 15].map(String.init).joined(separator:".")
        cursor = original; identity = BoardIdentity(key:token,firmware:firmware,cursor:original)
    }
    private func command(_ prefix: [UInt8], length: Int = 12) throws {
        try link.send(prefix + Array(repeating:0,count:max(0,length-prefix.count)))
    }
    private func response(_ wait: Double, _ matches: ([UInt8])->Bool) throws -> [UInt8]? {
        let end = ProcessInfo.processInfo.systemUptime + wait
        while true {
            let ms = Int((end-ProcessInfo.processInfo.systemUptime)*1000)
            if ms <= 0 { return nil }
            guard let r = try link.read(ms:ms) else { return nil }
            if r.count >= 16 && r[0] == 4 && matches(r) { return r }
        }
    }
    private func queryCursor() throws -> Int? {
        link.flush(); try command([5,0xeb,0xa0])
        if let r = try response(0.65,{ $0[3] == 0xaa && $0[4] == 0xac && $0[5] < 4 && $0[6] == 0xa0 }) { return Int(r[5])+1 }
        return nil
    }
    private func heartbeat() throws -> [UInt8]? {
        link.flush(); try command([5,0xec])
        return try response(0.85,{ $0[1] == 0xff && $0[15] == 0xec })
    }
    private func fetch(_ slot: Int, light: Bool) throws -> Data {
        guard (1...4).contains(slot) else { throw StudioError("板载预设位置无效。") }
        let tag: UInt8 = light ? 0xe5 : 0xeb, count = light ? 50 : 84
        var receivedCount=0
        var collected: [Int:Data] = [:]
        for _ in 0..<3 {
            // A cursor request separates consecutive reads and drains trailing packets of the previous slot.
            _ = try queryCursor()
            link.flush(); try command([5,tag,UInt8(slot-1)])
            cursor = slot
            var chunks: [Int:Data] = [:]
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while chunks.count < count {
                let left = deadline-ProcessInfo.processInfo.systemUptime
                if left <= 0 { break }
                guard let r = try response(min(left,0.85),{ $0[1] == 0xff && $0[15] == tag }) else { break }
                let index = Int(r[3])
                if index >= count { throw StudioError("手柄返回了与此型号不符的配置长度。") }
                let piece = Data(r[5..<15])
                if let previous = chunks[index], previous != piece { throw StudioError("同一段配置出现不同内容，请重新读取。") }
                chunks[index] = piece
            }
            for (index, piece) in chunks {
                if let previous=collected[index], previous != piece {
                    throw StudioError("重读期间预设内容发生了改变，请重新读取。")
                }
                collected[index]=piece
            }
            receivedCount=collected.count
            if receivedCount == count {
                let bytes = (0..<count).reduce(into:Data()) { $0.append(collected[$1]!) }
                let expected: [UInt8] = light ? [0,2] : [1,3]
                guard bytes.prefix(2).elementsEqual(expected) else { throw StudioError("这只手柄使用了另一版配置格式。") }
                settle(0.035); link.flush(); return bytes
            }
            _ = try heartbeat()
        }
        throw StudioError("\(slot) 号预设的\(light ? "灯效" : "按键")数据不完整（\(receivedCount)/\(count)）。请保持蓝灯，重新读取。")
    }
    func readSlot(_ slot: Int) throws -> PadProfile {
        let cfg = try fetch(slot,light:false)
        let led = try fetch(slot,light:true)
        let p = PadProfile(config:cfg,lighting:led); try p.validate(); return p
    }
    func activateForEditing(_ slot:Int)throws {
        guard (1...4).contains(slot) else {throw StudioError("无效的板载位置。")}
        if try queryCursor()==slot {cursor=slot;return}
        for _ in 0..<3 {
            try command([5,0x50,5,UInt8(slot-1)])
            settle(0.25)
            if try queryCursor()==slot {cursor=slot;return}
            _=try heartbeat()
        }
        throw StudioError("手柄没有确认切换到 \(slot) 号预设，请重新连接。")
    }
    func restoreCursor() throws {
        if cursor != identity.cursor { _ = try fetch(identity.cursor,light:false) }
    }
    func readSlots(_ slots: [Int]) throws -> [Int:PadProfile] {
        var result: [Int:PadProfile] = [:]
        do {
            for n in slots.filter({ $0 != identity.cursor }) + slots.filter({ $0 == identity.cursor }) {
                result[n] = try readSlot(n)
            }
            try restoreCursor()
            return result
        } catch { try? restoreCursor(); throw error }
    }
    private func transmit(_ bytes: Data, slot: Int, light: Bool, progress: (Double)->Void) throws {
        let start: UInt8 = light ? 0xe7 : 0xea, piece: UInt8 = light ? 0x33 : 0x22
        let count = bytes.count/10
        let header: [UInt8] = light ? [5,start,UInt8(slot-1),UInt8(count)] : [5,start,UInt8(count),0xa0,UInt8(slot-1)]
        func ack(_ idx: Int) throws {
            guard try response(1.8,{ r in
                r[1] == 0xff && r[2] == 0xf0 && Int(r[3]) == idx &&
                (r[15] == start || r[15] == piece)
            }) != nil else { throw StudioError("手柄未确认第 \(idx == 255 ? 0 : idx) 个数据包。原配置备份可在配置库中找到。") }
        }
        link.flush(); try command(header,length:14); try ack(255)
        for i in 0..<count {
            let packet = [UInt8(5),piece] + Array(bytes[i*10..<(i+1)*10]) + [0xa0,UInt8(i)]
            try link.send(packet); try ack(i+1)
            if i%7 == 0 || i==count-1 { progress(Double(i+1)/Double(count)) }
        }
    }
    // Caller has durably saved both the fresh device backup and the expected post-write image.
    @discardableResult
    func program(slot: Int, current: PadProfile, expected: PadProfile, progress: (Double)->Void) throws -> Bool {
        try expected.validate()
        guard (1...4).contains(slot), cursor == slot else { throw StudioError("预设发生切换，请重新预览。") }
        let mapping = current.config != expected.config
        let light = current.lighting != expected.lighting
        let stageMapping = mapping || (light && link is WhiteReports)
        if stageMapping { try transmit(expected.config,slot:slot,light:false) { progress(light ? $0*0.62 : $0) } }
        if light {
            if stageMapping { settle(0.5) }
            try transmit(expected.lighting,slot:slot,light:true) { progress(stageMapping ? 0.62+$0*0.38 : $0) }
        }
        if mapping || light {
            let p: [UInt8] = [5,0x50,3,expected.config[226],expected.config[225]]
            try command(p+[p.reduce(0,&+)])
            let saved = try response(2.5,{ $0[1] == 0xff && $0[3] == 0x50 && $0[4] == 3 && $0[5] == 1 }) != nil
            // The flash commit can outlast its acknowledgment, particularly on the receiver.
            settle(8)
            return saved
        }
        return true
    }
}

final class CaptureFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var running = true
    func stop() { lock.lock(); running=false; lock.unlock() }
    var active: Bool { lock.lock(); defer {lock.unlock()}; return running }
}
enum ButtonRecorder {
    static func listen(_ cancel: CaptureFlag, edges: (Int,Int,Bool)->Void) throws {
        let mode = DeviceMode.detect()
        guard mode.canRecord else { throw StudioError("请连接一只手柄，再开始录制。") }
        let borrowed=WhiteConnection.shared.current
        let link = try borrowed == nil ? USBReports(mode:mode == .white ? 1 : 2,recording:true) : nil
        if let borrowed { _=try borrowed.call(6) }
        var previous: UInt32?, first: Double?
        let deadline = ProcessInfo.processInfo.systemUptime + 65
        while cancel.active && ProcessInfo.processInfo.systemUptime < deadline {
            let sample = try borrowed?.call(5,ms:80) ?? link?.read(ms:80)
            guard let bytes=sample, bytes.count == 4 else { continue }
            let mask = bytes.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset*8) }
            defer { previous = mask }
            guard let last = previous, mask != last else { continue }
            let now = ProcessInfo.processInfo.systemUptime
            if first == nil { first = now }
            let ms = Int(((now-first!)*100).rounded())*10
            for id in 0..<28 where (mask ^ last) & (UInt32(1)<<id) != 0 {
                edges(ms,id,mask & (UInt32(1)<<id) != 0)
            }
        }
    }
}
