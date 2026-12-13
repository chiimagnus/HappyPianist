import Foundation
import MusicXML

public struct ScorePreparationIdentity: Codable, Equatable, Hashable, Sendable {
    public let songID: UUID
    public let scoreRevision: String

    public init(songID: UUID, scoreRevision: String) {
        self.songID = songID
        self.scoreRevision = scoreRevision
    }
}

public struct ScorePreparationOptions: Equatable, Sendable {
    public let scoreOrder: MusicXMLScoreOrder
    public let interpretationProfile: MusicXMLInterpretationProfile

    public init(scoreOrder: MusicXMLScoreOrder, interpretationProfile: MusicXMLInterpretationProfile = .generic) {
        self.scoreOrder = scoreOrder
        self.interpretationProfile = interpretationProfile
    }

    public static let written = ScorePreparationOptions(scoreOrder: .written)
    public static let referencePlayback = ScorePreparationOptions(scoreOrder: .performed)
    public static let r1ReferencePlayback = ScorePreparationOptions(
        scoreOrder: .performed, interpretationProfile: .r1PianoReference)
}
