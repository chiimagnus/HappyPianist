import Foundation

public struct PianoMechanicalTiming: Codable, Equatable, Sendable {
    public let attackSeconds: Double
    public let releaseSeconds: Double
    public init(attackSeconds: Double = 0.035, releaseSeconds: Double = 0.045) {
        self.attackSeconds = attackSeconds
        self.releaseSeconds = releaseSeconds
    }
    public static let r1 = PianoMechanicalTiming()
}

public struct PianoMechanicalGate: Codable, Equatable, Sendable {
    public let occurrenceID: String
    public let noteOn: Double
    public let noteOff: Double
    public var attackStart: Double
    public var releaseEnd: Double

    public init(occurrenceID: String, noteOn: Double, noteOff: Double, attackStart: Double, releaseEnd: Double) {
        self.occurrenceID = occurrenceID
        self.attackStart = attackStart
        self.noteOn = noteOn
        self.noteOff = noteOff
        self.releaseEnd = releaseEnd
    }
}
