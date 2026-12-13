import Foundation
import PianoPerformance
import MusicXML

public struct PracticeSongIdentity: Codable, Equatable, Hashable, Sendable {
    public let songID: UUID
    public let scoreRevision: String

    public init(songID: UUID, scoreRevision: String) {
        self.songID = songID
        self.scoreRevision = scoreRevision
    }
}

public struct PracticePreparationOptions: Equatable, Sendable {
    public let scoreOrder: MusicXMLScoreOrder
    public let interpretationProfile: MusicXMLInterpretationProfile
    public let pianoPerformancePlanning: PianoPerformancePlanningRequest?

    public init(scoreOrder: MusicXMLScoreOrder, interpretationProfile: MusicXMLInterpretationProfile = .generic,
                pianoPerformancePlanning: PianoPerformancePlanningRequest? = nil) {
        self.scoreOrder = scoreOrder
        self.interpretationProfile = interpretationProfile
        self.pianoPerformancePlanning = pianoPerformancePlanning
    }

    public static let practice = PracticePreparationOptions(
        scoreOrder: MusicXMLRealisticPlaybackDefaults.practiceScoreOrder
    )
    public static let referencePlayback = PracticePreparationOptions(
        scoreOrder: MusicXMLRealisticPlaybackDefaults.referencePlaybackScoreOrder
    )
    public static let r1ReferencePlayback = PracticePreparationOptions(
        scoreOrder: MusicXMLRealisticPlaybackDefaults.referencePlaybackScoreOrder,
        interpretationProfile: .r1PianoReference
    )
}
