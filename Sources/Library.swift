import Foundation

struct SlotRecord: Codable {
    let slot: Int
    let image: PadProfile
    let sha256: String
    init(_ number: Int, _ image: PadProfile) {
        self.slot = number; self.image = image; self.sha256 = image.digest
    }
}

struct PresetArchive: Codable {
    let format: String
    let version: Int
    var date: Date
    var records: [SlotRecord]
    init(_ slots: [Int: PadProfile]) {
        format = "Vader4Pro.PC"; version = 1; date = Date()
        records = slots.keys.sorted().map { SlotRecord($0, slots[$0]!) }
    }
    func validated() throws -> [Int:PadProfile] {
        guard format == "Vader4Pro.PC", version == 1, (1...4).contains(records.count) else { throw StudioError("无法识别这份黑武士预设归档。") }
        var slots: [Int:PadProfile] = [:]
        for record in records {
            guard (1...4).contains(record.slot), slots[record.slot] == nil, record.image.digest == record.sha256 else {
                throw StudioError("归档中的板载位置或 SHA-256 校验值异常，原始配置未被修改。")
            }
            try record.image.validate()
            slots[record.slot] = record.image
        }
        return slots
    }
    func save(_ url: URL) throws {
        _ = try validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

struct ImportChoice: Identifiable {
    let title: String
    let slots: [Int:PadProfile]
    var id: String { title }
}

enum ImportFile {
    static func load(_ url: URL) throws -> [ImportChoice] {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0 && size <= 2_000_000 else { throw StudioError("预设文件为空或过大。") }
        if url.pathExtension.lowercased() == "zip" {
            var originals: [Int:PadProfile] = [:]
            for n in 1...4 {
                func member(_ ext: String, _ length: Int) throws -> Data {
                    let name = "pc-\(n)-\(ext).bin"
                    if let bytes = try boundedZipMember(url, "原预设/"+name, length) { return bytes }
                    if let bytes = try boundedZipMember(url, name, length) { return bytes }
                    throw StudioError("ZIP 缺少 \(name)。")
                }
                let image = PadProfile(config:try member("config",840), lighting:try member("led",500))
                try image.validate(); originals[n] = image
            }
            var choices = [ImportChoice(title:"改键前的四个预设", slots:originals)]
            if let game = try boundedZipMember(url,"丝之歌-3号预设.bin",840), let previous = originals[3] {
                var copy = originals
                let image = PadProfile(config:game, lighting:previous.lighting)
                try image.validate(); copy[3] = image
                choices.insert(ImportChoice(title:"包含《丝之歌》的四个预设", slots:copy),at:0)
            }
            return choices
        }
        let archive = try JSONDecoder().decode(PresetArchive.self, from:Data(contentsOf:url))
        return [ImportChoice(title:url.deletingPathExtension().lastPathComponent,slots:try archive.validated())]
    }
    // Read only the exact named member, without expanding arbitrary archive paths onto disk.
    private static func boundedZipMember(_ url: URL, _ name: String, _ size: Int) throws -> Data? {
        let proc = Process(), pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
        proc.arguments = ["-p",url.path,name]
        proc.standardOutput = pipe; proc.standardError = FileHandle.nullDevice
        try proc.run()
        let stream = pipe.fileHandleForReading
        defer { try? stream.close() }
        var data = Data()
        while data.count <= size {
            guard let part = try stream.read(upToCount:size+1-data.count), !part.isEmpty else { break }
            data.append(part)
        }
        if data.count > size { if proc.isRunning { proc.terminate() }; proc.waitUntilExit(); throw StudioError("归档成员的长度异常。") }
        proc.waitUntilExit()
        if proc.terminationStatus == 11 { return nil }
        guard proc.terminationStatus == 0, data.count == size else { throw StudioError("归档成员损坏或长度不匹配。") }
        return data
    }
}

struct SlotDraft: Codable {
    var image: PadProfile
    var origin: String
    var baseline: PadProfile?
    var boardID: String?
    var dirty: Bool
}

struct PendingWrite: Codable {
    let id: String
    let slot: Int
    let expected: PadProfile
    let backupName: String
}

struct WorkspaceFile: Codable {
    var version = 1
    var slots: [Int:SlotDraft] = [:]
    var pending: PendingWrite?
    var selection = 3
    var page:String?
    static func dir(_ directory: URL? = nil) throws -> URL {
        let dir: URL
        if let directory { dir = directory }
        else {
            let base = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            dir = base.appendingPathComponent("VaderStudio",isDirectory:true)
        }
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir
    }
    static func library(in directory: URL? = nil) throws -> URL {
        let dir = try Self.dir(directory).appendingPathComponent("Backups",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir
    }
    static func load(at directory: URL? = nil) throws -> WorkspaceFile {
        let url = try dir(directory).appendingPathComponent("workspace.json")
        guard FileManager.default.fileExists(atPath:url.path) else { return Self() }
        let result = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        guard result.version == 1, result.slots.count <= 4, (1...4).contains(result.selection) else { throw StudioError("本地工作副本版本异常。") }
        for (n, draft) in result.slots {
            guard (1...4).contains(n) else { throw StudioError("本地预设位置异常。") }
            try draft.image.validate(); try draft.baseline?.validate()
        }
        if let p = result.pending { try p.expected.validate(); guard (1...4).contains(p.slot) else { throw StudioError("待核对的板载位置异常。") } }
        return result
    }
    func save(at directory: URL? = nil) throws {
        try JSONEncoder().encode(self).write(to: Self.dir(directory).appendingPathComponent("workspace.json"), options:.atomic)
    }
    static func backup(_ slots: [Int:PadProfile], prefix: String, in directory: URL? = nil) throws -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier:"en_US_POSIX"); f.dateFormat="yyyyMMdd-HHmmss"
        let name = "\(prefix)-\(f.string(from:Date()))-\(UUID().uuidString.prefix(8)).v4backup"
        let file = try library(in:directory).appendingPathComponent(name)
        try PresetArchive(slots).save(file)
        _ = try ImportFile.load(file)
        return file
    }
}
