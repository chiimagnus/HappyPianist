import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func clef(_ value: MusicXMLClef) -> ScoreClef {
        .init(signToken: value.sign?.rawValue, line: value.effectiveDisplayLine,
              octaveChange: value.octaveChange, numberToken: value.numberToken,
              style: style(value.style), isAdditional: value.isAdditional,
              isPrintObjectVisible: value.isPrintObjectVisible, isAfterBarline: value.isAfterBarline,
              editorial: value.editorial.map(editorial))
    }

    static func clefEvent(_ value: MusicXMLClefEvent) -> ScoreClefEvent {
        .init(tick: value.tick, clef: clef(value.clef),
              scope: .init(partID: value.scope.partID, staff: value.scope.staff ?? value.clef.staffNumber,
                           voice: value.scope.voice))
    }

    static func attributeTimeline(_ value: MusicXMLScore,
                                  displayStaffScopes: [Int: ScoreEventScope]? = nil) -> ScoreAttributeTimeline {
        let scopes: [Int: ScoreEventScope]
        if let displayStaffScopes {
            scopes = displayStaffScopes
        } else {
            let partIDs = Set(value.timeSignatureEvents.map(\.scope.partID)
                + value.keySignatureEvents.map(\.scope.partID) + value.clefEvents.map(\.scope.partID))
            if partIDs.count == 1, let partID = partIDs.first {
                scopes = [1: .init(partID: partID, staff: 1, voice: nil),
                          2: .init(partID: partID, staff: 2, voice: nil)]
            } else {
                scopes = [:]
            }
        }
        return .init(timeSignatureEvents: value.timeSignatureEvents.map(timeSignature),
                     keySignatureEvents: value.keySignatureEvents.map(keySignatureEvent),
                     clefEvents: value.clefEvents.map(clefEvent), displayStaffScopes: scopes)
    }

    static func meterComponent(_ value: MusicXMLMeter.Component) -> ScoreMeter.Component {
        .init(beatGroups: value.beatGroups, beatType: value.beatType)
    }
    static func meterSymbol(_ value: MusicXMLMeter.Symbol) -> ScoreMeter.Symbol {
        switch value {
        case .normal: .normal; case .common: .common; case .cut: .cut
        case .singleNumber: .singleNumber; case .note: .note; case .dottedNote: .dottedNote
        }
    }
    static func meterSeparator(_ value: MusicXMLMeter.Separator) -> ScoreMeter.Separator {
        switch value {
        case .none: .none; case .horizontal: .horizontal; case .diagonal: .diagonal
        case .vertical: .vertical; case .adjacent: .adjacent
        }
    }
    static func meterRelation(_ value: MusicXMLMeter.Relation) -> ScoreMeter.Relation {
        switch value {
        case .parentheses: .parentheses; case .bracket: .bracket; case .equals: .equals
        case .slash: .slash; case .space: .space; case .hyphen: .hyphen
        }
    }
    static func meterInterchangeable(_ value: MusicXMLMeter.Interchangeable) -> ScoreMeter.Interchangeable {
        .init(components: value.components.map(meterComponent), symbol: value.symbol.map(meterSymbol),
            separator: value.separator.map(meterSeparator), relation: value.relation.map(meterRelation))
    }
    static func meter(_ value: MusicXMLMeter) -> ScoreMeter {
        .init(components: value.components.map(meterComponent), symbol: value.symbol.map(meterSymbol),
            isSenzaMisura: value.isSenzaMisura, approximation: value.approximation,
            separator: value.separator.map(meterSeparator), isPrintObjectVisible: value.isPrintObjectVisible,
            senzaMisuraText: value.senzaMisuraText, interchangeable: value.interchangeable.map(meterInterchangeable),
            style: style(value.style), editorial: value.editorial.map(editorial))
    }
    static func timeSignature(_ value: MusicXMLTimeSignatureEvent) -> ScoreTimeSignatureEvent {
        .init(tick: value.tick, meter: meter(value.meter), scope: scope(value.scope))
    }
    static func keyOctave(_ value: MusicXMLKeyOctave) -> ScoreKeyOctave {
        .init(number: value.number, octave: value.octave)
    }
    static func keyAlteration(_ value: MusicXMLKeyAlteration) -> ScoreKeyAlteration {
        .init(step: value.step, alter: value.alter, accidentalToken: value.accidentalToken,
            smuflName: value.smuflName, accidental: explicitAccidental(value.accidental),
            hasUnsupportedAccidentalDeclaration: value.accidental.hasUnsupportedToken)
    }
    static func keySignature(_ value: MusicXMLKeySignature) -> ScoreKeySignature {
        switch value.content {
        case let .traditional(fifths, mode):
            .init(fifths: fifths, modeToken: mode, style: style(value.style),
                isPrintObjectVisible: value.isPrintObjectVisible, octaves: value.octaves.map(keyOctave),
                editorial: value.editorial.map(editorial))
        case let .nonTraditional(alterations):
            .init(alterations: alterations.map(keyAlteration), style: style(value.style),
                isPrintObjectVisible: value.isPrintObjectVisible, octaves: value.octaves.map(keyOctave),
                editorial: value.editorial.map(editorial))
        }
    }
    static func keyCancellation(_ value: MusicXMLKeyCancellation) -> ScoreKeyCancellation {
        .init(fifths: value.fifths, location: value.location.map {
            switch $0 { case .beforeBarline: .beforeBarline; case .before: .before; case .after: .after }
        }, octaves: value.octaves.map(keyOctave))
    }
    static func keySignatureEvent(_ value: MusicXMLKeySignatureEvent) -> ScoreKeySignatureEvent {
        .init(tick: value.tick, signature: keySignature(value.signature),
            cancellation: value.cancellation.map(keyCancellation), scope: scope(value.scope))
    }
}
