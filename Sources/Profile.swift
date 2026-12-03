import Foundation
import CryptoKit

struct StudioError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct PadKey: Identifiable, Hashable {
    let id: Int
    let name: String
    static let output = [
        PadKey(id: 0, name: "上"), .init(id: 1, name: "右"), .init(id: 2, name: "下"), .init(id: 3, name: "左"),
        .init(id: 4, name: "A"), .init(id: 5, name: "B"), .init(id: 7, name: "X"), .init(id: 8, name: "Y"),
        .init(id: 10, name: "LB"), .init(id: 11, name: "RB"), .init(id: 12, name: "LT"), .init(id: 13, name: "RT"),
        .init(id: 14, name: "左摇杆按下"), .init(id: 15, name: "右摇杆按下"), .init(id: 6, name: "SELECT"),
        .init(id: 9, name: "START"), .init(id: 27, name: "HOME")]
    static let extra = [PadKey(id: 19, name: "M2 · 左外背键"), .init(id: 18, name: "M1 · 右外背键"),
                        .init(id: 21, name: "M4"), .init(id: 20, name: "M3"), .init(id: 16, name: "C"), .init(id: 17, name: "Z")]
    static let inputs = extra + output.filter { $0.id != 27 }
    static let stick = ["回中","上","右上","右","右下","下","左下","左","左上"].enumerated().map { PadKey(id: 160+$0.offset, name: $0.element) }
    static func label(_ id: Int) -> String {
        if let match = (inputs + stick).first(where: { $0.id == id }) { return match.name }
        return "键 \(id)"
    }
    static func targetLabel(_ value: Int) -> String {
        switch value {
        case 255: return "默认"
        case 254: return "键盘 / 鼠标"
        case 32: return "宏"
        case 16...23: return "禁用"
        default: return label(value)
        }
    }
}

struct MacroStep: Equatable, Hashable, Codable {
    var ms: Int
    var key: Int
    var event: Int
    static let eventNames = [0:"松开", 1:"按下", 2:"左摇杆", 3:"右摇杆", 5:"保持"]
}

struct PadMacro: Equatable, Identifiable, Codable {
    var trigger: Int
    var mode: Int
    var interval: Int
    var steps: [MacroStep]
    var id: Int { trigger }
    static let modes = [0:"关闭", 1:"单次", 2:"按住循环", 3:"点击切换循环"]
}

enum DesktopKind:String, Codable, CaseIterable, Sendable {
    case key, left, right, middle, scrollUp, scrollDown
    var title:String { switch self {
    case .key:return "键盘按键"; case .left:return "鼠标左键"; case .right:return "鼠标右键"; case .middle:return "鼠标中键"
    case .scrollUp:return "滚轮向上"; case .scrollDown:return "滚轮向下" } }
}
struct DesktopAction: Codable, Equatable, Sendable {
    var kind:DesktopKind = .key
    var code=49
    // Bit 0 Control, bit 1 Option, bit 2 Shift, bit 3 Command.
    var modifiers=0
    static let keys:[Int:String] = [
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",
        18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",
        34:"I",35:"P",36:"Return",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",
        48:"Tab",49:"空格",50:"\u{0060}",51:"Delete",53:"Esc",96:"F5",97:"F6",98:"F7",99:"F3",100:"F8",101:"F9",
        103:"F11",109:"F10",111:"F12",115:"Home",116:"Page Up",117:"Forward Delete",118:"F4",119:"End",120:"F2",121:"Page Down",122:"F1",
        123:"←",124:"→",125:"↓",126:"↑"]
    var label:String {
        guard kind == .key else{return kind.title}
        let prefix=[(1,"⌃"),(2,"⌥"),(4,"⇧"),(8,"⌘")].filter{modifiers & $0.0 != 0}.map(\.1).joined()
        return prefix+(Self.keys[code] ?? "虚拟键 \(code)")
    }
}

struct PadProfile: Codable, Equatable, Sendable {
    var config: Data
    var lighting: Data
    var desktop: [Int:DesktopAction]? = nil

    func validate() throws {
        guard config.count == 840, config[0] == 1, config[1] == 3,
              lighting.count == 500, lighting[0] == 0, lighting[1] == 2 else {
            throw StudioError("此文件需要黑武士 4 Pro 的 3.1 版按键配置和 2.0 版灯效数据。")
        }
        _ = try readMacros()
        for (id,action) in desktop ?? [:] {
            guard (0...23).contains(id), target(id)==254, (0...127).contains(action.code), (0...15).contains(action.modifiers) else {
                throw StudioError("归档中的 Mac 键鼠映射异常。")
            }
        }
    }
    var name: String {
        var units: [UInt16] = []
        for i in stride(from: 770, to: 786, by: 2) {
            let u = UInt16(config[i]) | UInt16(config[i+1]) << 8
            if u == 0 || u == 0xffff { break }
            units.append(u)
        }
        return String(decoding: units, as: UTF16.self)
    }
    mutating func rename(_ value: String) throws {
        if value == name { return }
        guard !value.isEmpty, value.utf16.count <= 8, !value.utf16.contains(0), !value.utf16.contains(65535) else {
            throw StudioError("预设名称可以使用 1 至 8 个 UTF-16 单元。")
        }
        let encoded = value.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] }
        config.replaceSubrange(770..<786, with: encoded + Array(repeating: 0, count: 16-encoded.count))
    }
    func target(_ input: Int) -> Int { Int(config[13+input*3]) }
    func readMacros() throws -> [PadMacro] {
        guard config.count == 840 else { throw StudioError("按键配置长度异常。") }
        let count = Int(config[230])
        if count == 255 || count == 0 { return [] }
        guard count <= 5 else { throw StudioError("宏数量超出此型号的容量。") }
        var items: [PadMacro] = []
        var end = 236
        for i in 0..<count {
            let start = 236 + Int(config[231+i]) * 4
            guard start >= end, start+4 <= 768 else { throw StudioError("宏索引损坏。") }
            let steps = Int(config[start+1]) + Int(config[start+2])*256
            end = start+4+steps*4
            guard end <= 768 else { throw StudioError("宏动作长度超出了配置边界。") }
            let values = (0..<steps).map { j -> MacroStep in
                let p = start + 4 + 4*j
                return MacroStep(ms: (Int(config[p])+256*Int(config[p+1]))*10, key: Int(config[p+2]), event: Int(config[p+3]))
            }
            items.append(PadMacro(trigger: Int(config[start]), mode: Int(config[start+3]), interval: Int(config[820+i])*10, steps: values))
        }
        return items
    }
    mutating func setMacros(_ items: [PadMacro]) throws {
        let old = try readMacros()
        if items == old { return }
        guard items.count <= 5, Set(items.map(\.trigger)).count == items.count else {
            throw StudioError("每个预设最多 5 个宏，每个触发键只能分配一个宏。")
        }
        var head = [UInt8](repeating: 0, count: 6), records: [UInt8] = []
        head[0] = UInt8(items.count)
        for (i, m) in items.enumerated() {
            guard (0...255).contains(m.trigger), (0...255).contains(m.mode), (0...2550).contains(m.interval), m.interval%10 == 0,
                  m.steps.count <= 132, records.count/4 <= 255 else { throw StudioError("宏的长度或重复间隔超出手柄范围。") }
            head[i+1] = UInt8(records.count/4)
            records += [UInt8(m.trigger), UInt8(m.steps.count), 0, UInt8(m.mode)]
            var last = 0
            for step in m.steps {
                guard step.ms >= last, step.ms <= 655350, step.ms%10 == 0,
                      (0...255).contains(step.key), (0...255).contains(step.event) else {
                    throw StudioError("宏动作时间须按顺序排列，并以 10 毫秒为单位。")
                }
                let tick = step.ms/10
                records += [UInt8(tick & 255), UInt8(tick >> 8), UInt8(step.key), UInt8(step.event)]
                last = step.ms
            }
        }
        guard head.count+records.count <= 538 else { throw StudioError("这组宏超出了板载空间。请减少动作步数。") }
        var next = config
        next.replaceSubrange(230..<768, with: head+records+Array(repeating: 255, count: 538-head.count-records.count))
        for m in old where m.trigger < 32 && !items.contains(where: { $0.trigger == m.trigger }) {
            let p = 13 + m.trigger*3
            if next[p] == 32 { next[p] = 255 }
        }
        for (i, m) in items.enumerated() {
            next[820+i] = UInt8(m.interval/10)
            if m.trigger < 32 {
                let p = 13+m.trigger*3
                if next[p] != 32 { next[p] = 32; next[p+1] = 0; next[p+2] = 0 }
            }
        }
        config = next
        for m in items {desktop?.removeValue(forKey:m.trigger)}
        if desktop?.isEmpty==true {desktop=nil}
    }
    mutating func mapKey(_ input: Int, to target: Int) throws {
        guard PadKey.inputs.contains(where: { $0.id == input }),
              ([18,255]+PadKey.output.map(\.id)).contains(target) else { throw StudioError("这个目标不属于板载手柄按键。") }
        if self.target(input) == target { return }
        let macros = try readMacros()
        if macros.contains(where: { $0.trigger == input }) { try setMacros(macros.filter { $0.trigger != input }) }
        let p = 13 + input*3
        config[p] = UInt8(target); config[p+1] = 0; config[p+2] = 0
        desktop?.removeValue(forKey:input);if desktop?.isEmpty==true{desktop=nil}
    }
    mutating func setDesktop(_ input:Int,_ action:DesktopAction)throws {
        guard (0...23).contains(input), (0...127).contains(action.code), (0...15).contains(action.modifiers) else {throw StudioError("不支持此键鼠映射。")}
        let list=try readMacros()
        if list.contains(where:{$0.trigger==input}) {try setMacros(list.filter{$0.trigger != input})}
        let i=13+input*3
        config[i]=254;config[i+1]=0;config[i+2]=0
        var table=desktop ?? [:];table[input]=action;desktop=table
    }
    func annotated(from local:PadProfile?)->PadProfile {
        var result=self
        let saved=local?.desktop?.filter { (0...23).contains($0.key) && self.target($0.key)==254 }
        result.desktop=(saved?.isEmpty==false) ? saved : nil
        return result
    }
    mutating func turbo(_ input: Int, mode: Int, rate: Int) throws {
        guard PadKey.inputs.contains(where: { $0.id == input }), (0...2).contains(mode), (1...30).contains(rate),
              target(input) != 32, target(input) != 254 else { throw StudioError("请选择普通手柄映射后再设置连发。") }
        let p = 13 + input*3
        config[p+1] = UInt8(mode); config[p+2] = mode == 0 ? 0 : UInt8(rate)
    }
    var digest: String {
        var material=config + lighting
        if let desktop, !desktop.isEmpty {
            material.append(contentsOf:"VaderStudio.mac.keys.v1\n".utf8)
            for (k,a) in desktop.sorted(by:{$0.key<$1.key}) {material.append(contentsOf:"\(k),\(a.kind.rawValue),\(a.code),\(a.modifiers)\n".utf8)}
        }
        return SHA256.hash(data:material).map { String(format:"%02x",$0) }.joined()
    }
    func sameSettings(as other: PadProfile) -> Bool {
        // These two bytes are the hardware save revision. All other bytes, including unused fields, must match.
        config.count == 840 && other.config.count == 840 && config.prefix(225) == other.config.prefix(225)
        && config.dropFirst(227) == other.config.dropFirst(227) && lighting == other.lighting
    }
}
