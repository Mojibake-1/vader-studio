import Foundation
@main enum ReadDevice {
    static func main() {
        do { try run() } catch { FileHandle.standardError.write(Data((error.localizedDescription+"\n").utf8)); exit(1) }
    }
    static func run() throws {
        print("模式",DeviceMode.detect().label)
        if CommandLine.arguments.contains("--wait") {
            let end = Date(timeIntervalSinceNow:600)
            while DeviceMode.detect() != .blue && Date() < end { Thread.sleep(forTimeInterval:0.5) }
        }
        let board = try PadBoard(USBReports())
        print("固件",board.identity.firmware,"起始位置",board.identity.cursor)
        let images = try board.readSlots([1,2,3,4])
        for n in 1...4 {
            let p = images[n]!
            print(n,p.name,try p.readMacros().map { "\($0.trigger):\($0.steps.count)" },p.digest.prefix(12))
        }
        if let index = CommandLine.arguments.firstIndex(of:"--save"), index+1 < CommandLine.arguments.count {
            try PresetArchive(images).save(URL(fileURLWithPath:CommandLine.arguments[index+1]))
        }
    }
}
