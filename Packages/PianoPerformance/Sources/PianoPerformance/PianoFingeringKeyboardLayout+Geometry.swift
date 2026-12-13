import Foundation

public extension PianoFingeringKeyboardLayout {
    enum GeometryError: Error { case invalidCanonicalPiano }

    /// The full footprint contains every finite-cap contact, without assuming a pad size or touch point.
    static func fromPianoGeometry(_ data: Data) throws -> PianoFingeringKeyboardLayout {
        let geometry = try JSONDecoder().decode(PianoGeometry.self, from: data)
        guard geometry.version == 1, geometry.units == "metres", geometry.upAxis == "Y",
              geometry.pianistDirection == "+Z", geometry.keys.allSatisfy({
                  $0.width.isFinite && $0.width > 0 && $0.pivot.count == 3 && $0.pivot.allSatisfy(\.isFinite)
                      && $0.pivot[0] == $0.x && $0.rotationAxis == [1, 0, 0]
                      && Float($0.x).isFinite && Float($0.width).isFinite
              }) else { throw GeometryError.invalidCanonicalPiano }
        let result = PianoFingeringKeyboardLayout(keys: geometry.keys.map { key in
            // ponytail: 生成器的中心保留 7 位小数，GLB 变换/顶点用 Float；包络向外覆盖序列化误差，不缩 footpad。
            let padding = 0.00000005 + Double(Float(key.x).ulp) + Double(Float(key.width).ulp)
            return .init(midiNote: key.midi, kind: key.black ? .black : .white, localX: key.x,
                contactHalfWidth: key.width / 2 + padding)
        })
        guard result.isCanonicalPiano else {
            throw GeometryError.invalidCanonicalPiano
        }
        return result
    }

    var isCanonicalPiano: Bool {
        keys.map(\.midiNote) == Array(21...108)
            && keys.allSatisfy { $0.localX.isFinite && $0.contactHalfWidth.isFinite && $0.contactHalfWidth > 0
                && $0.minimumContactX.isFinite && $0.maximumContactX.isFinite
                && ($0.kind == .black) == [1, 3, 6, 8, 10].contains($0.midiNote % 12) }
            && zip(keys, keys.dropFirst()).allSatisfy { $0.localX < $1.localX }
    }
}

private struct PianoGeometry: Decodable {
    struct Key: Decodable {
        let midi: Int; let black: Bool; let x: Double; let width: Double
        let pivot: [Double]; let rotationAxis: [Double]
    }
    let version: Int
    let units: String
    let upAxis: String
    let pianistDirection: String
    let keys: [Key]
}
