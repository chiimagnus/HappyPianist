import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func writtenAccidentalMark(_ value: MusicXMLWrittenAccidentalMark) -> ScoreWrittenAccidentalMark? {
        guard let symbol = accidental(value.accidental) else { return nil }
        let attachment: ScoreAccidentalMarkAttachment = switch value.attachment {
        case .note: .note
        case let .ornament(id): .ornament(id.map(notationID))
        }
        return .init(sourceID: value.sourceID.map(notationID), attachment: attachment, accidental: symbol,
                     size: value.size.map(noteSize), parenthesized: value.parenthesized, bracketed: value.bracketed,
                     style: style(value.style), isPrintObjectVisible: value.isPrintObjectVisible)
    }

    static func performanceNotation(_ value: MusicXMLPerformanceNotation) -> ScorePerformanceNotation {
        .init(sourceID: value.sourceID.map(notationID), kind: notationKind(value.kind),
              diagnosticKindToken: value.diagnosticKindToken, text: value.textToken, lineAppearance: line(value.line),
              isPrintObjectVisible: value.isPrintObjectVisible, editorial: value.editorial.map(editorial),
              noteLineKind: value.noteLineKind.map(noteLineKind),
              hasSupportedNoteLineAppearance: value.hasSupportedNoteLineAppearance,
              writtenOrnament: value.ornament.flatMap(ornament),
              writtenSingleTremolo: value.tremolo.flatMap(singleTremolo),
              isDoubleTremoloEndpoint: value.isDoubleTremoloEndpoint,
              writtenTremoloStrokeCount: value.writtenTremoloStrokeCount,
              writtenAccidentalMark: value.writtenAccidentalMark.flatMap(writtenAccidentalMark),
              writtenPauseAppearance: value.pauseAppearance.map(articulationAppearance),
              writtenPointRuns: value.pointContent?.runs.map(pointRun))
    }

    static func stem(_ value: MusicXMLStem) -> ScoreStem {
        switch value {
        case .unspecified: .unspecified; case .up: .up; case .down: .down
        case .none: .none; case .double: .double
        case let .unsupported(token): .unsupported(sourceToken: token)
        }
    }

    static func arpeggiate(_ value: MusicXMLArpeggiate) -> ScoreArpeggiate {
        .init(sourceID: value.sourceID.map(notationID), groupID: value.normalizedNumberToken,
              direction: value.direction.map { $0 == .up ? .up : .down },
              hasSupportedDirection: value.hasSupportedDirection,
              style: style(value.style), isPrintObjectVisible: value.isPrintObjectVisible)
    }

    static func tupletMode(_ value: MusicXMLTupletDisplayMode) -> ScoreTupletDisplayMode {
        switch value { case .actual: .actual; case .both: .both; case .none: .none }
    }

    static func tupletPortion(_ value: MusicXMLTupletPortion) -> ScoreTupletPortion {
        .init(number: value.number, hasNumber: value.hasNumber,
              noteType: value.noteType.map(noteType), hasType: value.hasType,
              numberStyle: style(value.numberStyle), typeStyle: style(value.typeStyle),
              dotStyles: value.dotStyles.map(style))
    }

    static func tuplet(_ value: MusicXMLTuplet) -> ScoreTuplet {
        .init(sourceID: value.sourceID.map(notationID), groupID: value.matchingNumber,
              role: value.traversalRole.map {
                  switch $0 { case .start: .start; case .stop: .stop; case .continuation: .continuation }
              },
              numberToken: value.numberToken, bracket: value.bracket, placement: value.placement.map(placement),
              showNumber: tupletMode(value.resolvedShowNumber),
              showType: tupletMode(value.resolvedShowType),
              lineShape: value.resolvedLineShape == .straight ? .straight : .curved,
              actual: value.actual.map(tupletPortion), normal: value.normal.map(tupletPortion),
              isPrintObjectVisible: value.isPrintObjectVisible)
    }

    static func beamValue(_ value: MusicXMLBeamValue) -> ScoreBeamValue {
        switch value {
        case .begin: .begin; case .continue: .continue; case .end: .end
        case .forwardHook: .forwardHook; case .backwardHook: .backwardHook
        case let .unsupported(token): .unsupported(sourceToken: token)
        }
    }

    static func beamFan(_ value: MusicXMLBeamFan) -> ScoreBeamFan {
        switch value { case .accel: .accel; case .rit: .rit; case .none: .none }
    }

    static func beam(_ value: MusicXMLBeamAssociation.Member) -> ScoreNotationProjection.BeamFact {
        .init(groupID: .init(partID: value.groupID.partID, voice: value.groupID.voice,
                            numberToken: value.groupID.numberToken,
                            startSourceNoteID: noteID(value.groupID.startSourceNoteID)),
              sourceOrdinal: value.sourceOrdinal, level: value.beam.level, value: beamValue(value.beam.value),
              fan: value.beam.fan.map(beamFan), color: value.beam.color, idToken: value.beam.idToken)
    }

    static func notationKind(_ value: MusicXMLPerformanceNotationKind) -> ScorePerformanceNotationKind {
        switch value {
        case .slur: .slur; case .trillMark: .trillMark; case .mordent: .mordent
        case .invertedMordent: .invertedMordent; case .turn: .turn; case .invertedTurn: .invertedTurn
        case .tremolo: .tremolo; case .glissando: .glissando; case .accidentalMark: .accidentalMark
        case .breathMark: .breathMark; case .caesura: .caesura; case .dynamics: .dynamics; case .harmonic: .harmonic; case .arrow: .arrow; case .other: .other
        }
    }

    static func noteLineKind(_ value: MusicXMLNoteLineKind) -> ScoreNoteLinePairing.Kind {
        switch value { case .glissando: .glissando; case .slide: .slide; case .wavyLine: .wavyLine }
    }

    static func ornament(_ value: MusicXMLOrnament) -> ScoreWrittenOrnament? {
        switch value {
        case .trill: return .init(shape: .glyph(.trill))
        case let .mordent(inverted, long, approach, departure):
            func direction(_ value: MusicXMLPlacement) -> ScoreWrittenOrnament.Direction? {
                switch value { case .above: .above; case .below: .below; case .unsupported: nil }
            }
            if approach != nil || departure != nil {
                return .init(shape: .compoundMordent(isInverted: inverted, isLong: long,
                    approach: approach.flatMap(direction), departure: departure.flatMap(direction)))
            }
            return .init(shape: .glyph(long
                ? (inverted ? .tremblement : .precompTrillWithMordent)
                : (inverted ? .invertedMordent : .mordent)))
        case let .turn(inverted, slashed, delayed):
            let shape: ScoreWrittenOrnament.Shape = slashed
                ? (inverted ? .invertedSlashedTurn : .glyph(.slashedTurn))
                : .glyph(inverted ? .invertedTurn : .turn)
            return .init(shape: shape, timing: delayed ? .delayed : .noteOnset)
        case let .verticalTurn(inverted):
            return .init(shape: .glyph(inverted ? .invertedVerticalTurn : .verticalTurn))
        case .shake: return .init(shape: .glyph(.tremblement))
        case .haydn: return .init(shape: .glyph(.haydn))
        case .schleifer: return .init(shape: .glyph(.schleifer))
        case let .other(name):
            return ScoreOrnamentGlyph(smuflName: name).map { .init(shape: .glyph($0)) }
        }
    }

    static func singleTremolo(_ value: MusicXMLTremolo) -> ScoreSingleTremolo? {
        guard let count = value.writtenStrokeCount else { return nil }
        switch value.role {
        case .single: return .measured(strokes: count)
        case .unmeasured where count == 0:
            return ScoreTremoloGlyph(rawValue: value.smuflName ?? "buzzRoll").map { .unmeasured(glyph: $0) }
        default: return nil
        }
    }
}
