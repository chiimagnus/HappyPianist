import Foundation
import MusicCore

final class MusicXMLParserDelegate: NSObject {
    typealias TempoSource = MusicXMLParserDelegateState.TempoSource
    typealias RawTempoEvent = MusicXMLParserDelegateState.RawTempoEvent

    var state = MusicXMLParserDelegateState()
    private let isCancelled: @Sendable () -> Bool
    private(set) var wasCancelled = false

    init(isCancelled: @escaping @Sendable () -> Bool) {
        self.isCancelled = isCancelled
        super.init()
    }

    func abortIfCancelled(_ parser: XMLParser) -> Bool {
        guard isCancelled() else { return false }
        wasCancelled = true
        parser.abortParsing()
        return true
    }

    var scoreVersion: String? {
        state.scoreVersion
    }

    var workTitle: String? { state.workTitle }
    var movementTitle: String? { state.movementTitle }
    var composers: [String] { state.composers }

    var partMetadata: [MusicXMLPartMetadata] {
        state.partMetadataOrder.compactMap { state.partMetadataByID[$0] }
    }

    var metadataError: MusicXMLParserError? {
        state.metadataError
    }

    var writtenRhythmError: MusicXMLParserError? {
        state.writtenRhythmError
    }

    var notes: [MusicXMLNoteEvent] {
        state.notes
    }

    var tempoEvents: [MusicXMLTempoEvent] {
        state.tempoEvents
    }

    var soundDirectives: [MusicXMLSoundDirective] {
        state.soundDirectives
    }

    var pedalEvents: [MusicXMLPedalEvent] {
        state.pedalEvents
    }

    var dynamicEvents: [MusicXMLDynamicEvent] {
        state.dynamicEvents
    }

    var wedgeEvents: [ScoreWedgeEvent] {
        state.wedgeEvents
    }

    var fermataEvents: [MusicXMLFermataEvent] {
        state.fermataEvents
    }

    var timeSignatureEvents: [ScoreTimeSignatureEvent] {
        state.timeSignatureEvents
    }

    var keySignatureEvents: [ScoreKeySignatureEvent] {
        state.keySignatureEvents
    }

    var clefEvents: [ScoreClefEvent] {
        state.clefEvents
    }

    var transposeEvents: [MusicXMLTransposeEvent] {
        state.transposeEvents
    }

    var octaveShiftEvents: [MusicXMLOctaveShiftEvent] {
        state.octaveShiftEvents
    }

    var wordsEvents: [MusicXMLWordsEvent] {
        state.wordsEvents
    }

    var writtenDirections: [MusicXMLWrittenDirection] {
        state.writtenDirections
    }

    var writtenBarlines: [MusicXMLWrittenBarline] {
        state.writtenBarlines
    }

    var writtenAttributes: [MusicXMLWrittenAttribute] { state.writtenAttributes }
    var writtenDefaults: MusicXMLWrittenElement? { state.writtenDefaults }
    var writtenMeasureAttributes: [ScoreSourceMeasureID: [String: String]] { state.writtenMeasureAttributes }

    var measures: [ScoreMeasureSpan] {
        state.measures
    }

    var repeatDirectives: [MusicXMLRepeatDirective] {
        state.repeatDirectives
    }

    var endingDirectives: [MusicXMLEndingDirective] {
        state.endingDirectives
    }
}
