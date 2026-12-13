import MusicCore
@testable import MusicXML
@testable import ScorePreparation

// These fixtures preserve the original raw-token constructor tests.
// Only the SDK's real decoder interprets their source syntax.
func sdkRawNotationFixture(
    sourceID: ScoreNotationSourceID?, kind: MusicXMLPerformanceNotationKind,
    rawElementToken: String, typeToken: String?, numberToken: String?,
    placementToken: String?, textToken: String?, attributes: [String: String],
    isPrintObjectVisible: Bool = true,
    accidentalMarkAttachment: ScoreAccidentalMarkAttachment? = nil
) -> MusicXMLPerformanceNotation {
    let attachment = accidentalMarkAttachment.map { value -> MusicXMLAccidentalMarkAttachment in
        switch value {
        case .note: .note
        case let .ornament(owner): .ornament(owner.map(sdkNotationFixtureID))
        }
    }
    return .init(sourceID: sourceID.map(sdkNotationFixtureID), kind: kind,
        rawElementToken: rawElementToken, typeToken: typeToken, numberToken: numberToken,
        placementToken: placementToken, textToken: textToken, attributes: attributes,
        isPrintObjectVisible: isPrintObjectVisible, accidentalMarkAttachment: attachment)
}

func mappedRawNotationFixture(
    sourceID: ScoreNotationSourceID?, kind: MusicXMLPerformanceNotationKind,
    rawElementToken: String, typeToken: String?, numberToken: String?,
    placementToken: String?, textToken: String?, attributes: [String: String],
    isPrintObjectVisible: Bool = true,
    accidentalMarkAttachment: ScoreAccidentalMarkAttachment? = nil
) -> ScorePerformanceNotation {
    MusicXMLCoreMapping.performanceNotation(sdkRawNotationFixture(
        sourceID: sourceID, kind: kind, rawElementToken: rawElementToken,
        typeToken: typeToken, numberToken: numberToken, placementToken: placementToken,
        textToken: textToken, attributes: attributes, isPrintObjectVisible: isPrintObjectVisible,
        accidentalMarkAttachment: accidentalMarkAttachment))
}

private func sdkNotationFixtureID(_ id: ScoreNotationSourceID) -> MusicXMLNotationID {
    let note = id.sourceNoteID
    return .init(sourceNoteID: .init(partID: note.partID,
        sourceMeasureIndex: note.sourceMeasureIndex,
        sourceMeasureNumberToken: note.sourceMeasureNumberToken,
        staff: note.staff, voice: note.voice, sourceOrdinal: note.sourceOrdinal),
        sourceOrdinal: id.sourceOrdinal)
}
