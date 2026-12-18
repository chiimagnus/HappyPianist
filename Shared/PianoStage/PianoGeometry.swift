import Foundation

struct PianoGeometry: Codable, Sendable {
    enum Failure: Error, Equatable, Sendable { case invalid }

    struct Key: Codable, Sendable {
        let midi: Int
        let node: String
        let maxAngle: Float
        let pivot: [Float]
        let black: Bool
        let x: Float
        let width: Float
        let top: Float
        let front: Float
        let back: Float
    }
    struct Pedal: Codable, Sendable {
        let node: String
        let axis: [Float]
        let maxAngle: Float
        let pivot: [Float]
    }
    struct Bench: Codable, Sendable {
        let node: String
        let seatHeight: Float
    }
    struct Dampers: Codable, Sendable {
        struct Action: Codable, Sendable {
            let midi: Int
            let node: String
            let restPosition: [Float]
            let rotationY: Float
        }
        let node: String
        let lift: Float
        let keyLiftStart: Float
        let pedalLiftStart: Float
        let pedalLiftEnd: Float
        let action: [Action]
    }
    let version: Int
    let units: String
    let upAxis: String
    let pianistDirection: String
    let keys: [Key]
    let sustain: Pedal
    let dampers: Dampers
    let bench: Bench?

    func validate() throws {
        func vector(_ value: [Float]) -> Bool { value.count == 3 && value.allSatisfy(\.isFinite) }
        guard version == 1, units == "metres", upAxis == "Y", pianistDirection == "+Z",
              keys.count == 88, keys.map(\.midi) == Array(21...108),
              Set(keys.map(\.node)).count == 88,
              keys.allSatisfy({ !$0.node.isEmpty && $0.maxAngle.isFinite && $0.maxAngle > 0
                  && $0.maxAngle < 0.5 && vector($0.pivot)
                  && $0.x.isFinite && $0.width.isFinite && $0.width > 0 && $0.top.isFinite
                  && $0.front.isFinite && $0.back.isFinite && $0.front > $0.back }),
              !sustain.node.isEmpty, sustain.axis == [1, 0, 0], vector(sustain.pivot),
              sustain.maxAngle.isFinite, sustain.maxAngle > 0, sustain.maxAngle < 0.5,
              !dampers.node.isEmpty, dampers.lift.isFinite, dampers.lift > 0, dampers.lift <= 0.02,
              dampers.keyLiftStart.isFinite, (0..<1).contains(dampers.keyLiftStart),
              dampers.pedalLiftStart.isFinite, dampers.pedalLiftEnd.isFinite,
              dampers.pedalLiftStart >= 0, dampers.pedalLiftStart < dampers.pedalLiftEnd,
              dampers.pedalLiftEnd <= 1, dampers.action.count == 69,
              dampers.action.map(\.midi) == Array(21...89),
              Set(dampers.action.map(\.node)).count == 69,
              dampers.action.allSatisfy({ !$0.node.isEmpty && vector($0.restPosition) && $0.rotationY.isFinite })
        else { throw Failure.invalid }
        if let bench {
            guard !bench.node.isEmpty, bench.seatHeight.isFinite, bench.seatHeight > 0 else { throw Failure.invalid }
        }
    }
}
