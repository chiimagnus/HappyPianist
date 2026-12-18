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

    /// The same finger can remain on the same key when its fully released end
    /// is exactly the next attack's start. A different key needs positive
    /// movement time. This is necessary to plan a transfer, not a motion proof.
    public static func permitsFingerTransfer(
        from releasedKey: Int, at releaseEnd: Double, to attackedKey: Int, at attackStart: Double
    ) -> Bool {
        releaseEnd < attackStart || (releaseEnd == attackStart && releasedKey == attackedKey)
    }

    public init(occurrenceID: String, noteOn: Double, noteOff: Double, attackStart: Double, releaseEnd: Double) {
        self.occurrenceID = occurrenceID
        self.attackStart = attackStart
        self.noteOn = noteOn
        self.noteOff = noteOff
        self.releaseEnd = releaseEnd
    }
}
