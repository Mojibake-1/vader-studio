import Foundation

extension PadProfile {
    static let lightPresets = ["自定义", "流光", "呼吸", "渐变", "按键反馈", "常亮", "关闭"]

    mutating func setLightPreset(_ preset: Int) {
        guard Self.lightPresets.indices.contains(preset) else { return }
        lighting[8] = UInt8(preset)
        guard preset > 0 else { return }
        let black: [UInt8] = [0, 0, 0]
        let phases: [[UInt8]] = [[255, 0, 0], [255, 255, 0], [0, 255, 0],
                                  [0, 255, 255], [0, 0, 255], [255, 0, 255]]
        // Front view, from the upper left end of the V to the upper right.
        let positions = [3, 4, 0, 1, 2]
        var first = positions.map { zone in
            let i = 20 + 30 * zone
            return Array(lighting[i..<i + 3])
        }
        if first.allSatisfy({ $0 == black }) {
            first = [[30, 78, 214], [31, 113, 231], [30, 162, 216], [31, 113, 231], [30, 78, 214]]
        }
        let primary = first.first(where: { $0 != black }) ?? [30, 78, 214]
        let dark = Array(repeating: black, count: 5)
        let frames: [[[UInt8]]]
        switch preset {
        case 1: frames = (0..<5).map { step in (0..<5).map { first[($0 + step) % 5] } }
        case 2: frames = [Array(repeating: primary, count: 5), dark]
        case 3: frames = phases.map { Array(repeating: $0, count: 5) }
        case 4: frames = [first, dark]
        case 5: frames = [first]
        default: frames = [dark]
        }
        lighting[2] = preset == 4 ? 1 : 0
        lighting[4] = UInt8(frames.count - 1)
        for (index, zone) in positions.enumerated() {
            for step in 0..<10 {
                let i = 20 + 30 * zone + 3 * step
                lighting.replaceSubrange(i..<i + 3, with: step < frames.count ? frames[step][index] : black)
            }
        }
    }
}
