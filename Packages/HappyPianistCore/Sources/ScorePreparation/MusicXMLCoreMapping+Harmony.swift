import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func harmonicMark(_ visit: MusicXMLHarmonicVisit, displayStaff: Int?) -> ScoreNotationProjection.Mark {
        let declaration = visit.declaration
        let occurrence = measureOccurrence(visit.measure.occurrenceID)
        let kind: ScoreNotationProjection.Mark.Kind
        let run: ScoreWrittenPointMark.Run
        switch declaration.content {
        case let .harmony(value):
            kind = .harmony
            run = .harmony(.init(chords: value.chords.map(harmonyChord),
                isPrintObjectVisible: declaration.isPrintObjectVisible,
                hasUnsupportedVisibility: declaration.hasUnsupportedVisibility,
                effectiveKeySignature: visit.effectiveKeySignature.map(keySignature),
                isPositionResolved: visit.issue == nil && visit.tick != nil,
                arrangement: value.arrangement.flatMap { .init(rawValue: $0.rawValue) },
                analysisType: value.analysisType.flatMap { .init(rawValue: $0.rawValue) },
                hasUnsupportedDeclaration: value.hasUnsupportedDeclaration))
        case let .figuredBass(value):
            kind = .figuredBass
            run = .figuredBass(figuredBass(value, visit: visit))
        }
        return .init(id: harmonicMarkID(occurrence, ordinal: declaration.sourceOrdinal),
            tick: visit.tick ?? visit.measure.startTick, staff: displayStaff, voice: visit.scope.voice,
            kind: kind, text: nil, placement: declaration.style.placement.map(placement),
            attachedNoteID: visit.anchorNoteID.map(noteOccurrence),
            writtenPoint: .init(owner: .measure(occurrence, ordinal: declaration.sourceOrdinal),
                sourceElementOrdinal: declaration.sourceOrdinal, horizontalOriginTick: visit.measure.startTick,
                style: style(declaration.style), runs: [run], editorial: declaration.editorial.map(editorial),
                horizontalOrigin: .measureBoundary, musicalOriginTick: visit.musicalOriginTick),
            sourceLocation: sourceLocation(visit.measure.occurrenceID, declaration.sourceReference))
    }

    static func harmonicMarkID(_ measure: ScoreMeasureOccurrenceID, ordinal: Int) -> String {
        let source = measure.sourceMeasureID
        return "harmonic:\(source.partID):\(source.sourceMeasureIndex):\(measure.occurrenceIndex):\(ordinal)"
    }

    static func harmonyText(_ value: MusicXMLHarmony.Text) -> ScoreHarmony.Text {
        .init(value.text, style: style(value.style))
    }
    static func harmonyAlteration(_ value: MusicXMLHarmony.Alteration) -> ScoreHarmony.Alteration {
        .init(semitones: value.semitones, location: value.location.flatMap { .init(rawValue: $0.rawValue) },
            isPrintObjectVisible: value.isPrintObjectVisible, style: style(value.style),
            hasUnsupportedDeclaration: value.hasUnsupportedDeclaration)
    }
    static func harmonyPitch(_ value: MusicXMLHarmony.Pitch) -> ScoreHarmony.Pitch {
        .init(step: value.step.flatMap { .init(rawValue: $0.rawValue) }, text: value.text,
            style: style(value.style), alteration: value.alteration.map(harmonyAlteration))
    }
    static func harmonyBase(_ value: MusicXMLHarmony.Base) -> ScoreHarmony.Base {
        switch value {
        case let .root(pitch): .root(harmonyPitch(pitch))
        case let .function(text): .function(harmonyText(text))
        case let .numeral(numeral):
            .numeral(.init(value: numeral.value, text: numeral.text, style: style(numeral.style),
                alteration: numeral.alteration.map(harmonyAlteration), key: numeral.key.map {
                    .init(fifths: $0.fifths, mode: $0.mode.flatMap { .init(rawValue: $0.rawValue) },
                        isPrintObjectVisible: $0.isPrintObjectVisible, hasUnsupportedDeclaration: $0.hasUnsupportedDeclaration)
                }))
        }
    }
    static func harmonyChord(_ value: MusicXMLHarmony.Chord) -> ScoreHarmony.Chord {
        .init(base: value.base.map(harmonyBase), kind: value.kind.flatMap { .init(rawValue: $0.rawValue) },
            kindText: value.kindText, kindStyle: style(value.kindStyle), useSymbols: value.useSymbols,
            stackDegrees: value.stackDegrees, parenthesesDegrees: value.parenthesesDegrees,
            bracketDegrees: value.bracketDegrees,
            inversion: value.inversion.map { .init(value: $0.value, text: $0.text, style: style($0.style)) },
            bass: value.bass.map {
                .init(pitch: harmonyPitch($0.pitch), separator: $0.separator.map(harmonyText),
                    arrangement: $0.arrangement.flatMap { .init(rawValue: $0.rawValue) },
                    hasUnsupportedDeclaration: $0.hasUnsupportedDeclaration)
            }, degrees: value.degrees.map {
                .init(value: $0.value, valueText: $0.valueText, symbol: $0.symbol.flatMap { .init(rawValue: $0.rawValue) },
                    valueStyle: style($0.valueStyle), alteration: $0.alteration, plusMinus: $0.plusMinus,
                    alterationStyle: style($0.alterationStyle), type: $0.type.flatMap { .init(rawValue: $0.rawValue) },
                    typeText: $0.typeText, typeStyle: style($0.typeStyle), isPrintObjectVisible: $0.isPrintObjectVisible,
                    hasUnsupportedDeclaration: $0.hasUnsupportedDeclaration)
            }, hasUnsupportedDeclaration: value.hasUnsupportedDeclaration)
    }
    static func figuredBass(_ value: MusicXMLFiguredBass, visit: MusicXMLHarmonicVisit) -> ScoreFiguredBass {
        .init(figures: value.figures.map {
            .init(prefix: $0.prefix.map(figureSymbol), number: $0.number.map(harmonyText),
                suffix: $0.suffix.map(figureSymbol), extensionLine: $0.extensionLine.map {
                    .init(role: $0.role.map {
                        switch $0 {
                        case .start: .start; case .continuation: .continuation; case .stop: .stop; case .automatic: .automatic
                        }
                    }, style: style($0.style))
                }, editorial: $0.editorial.map(editorial))
        }, extensionSpans: visit.extensionSpans.map {
            .init(figureIndex: $0.figureIndex, endTick: $0.endTick, end: $0.end.map {
                .init(measure: measureOccurrence($0.measure), declarationOrdinal: $0.declarationOrdinal, figureIndex: $0.figureIndex)
            })
        }, unresolvedExtensionIndices: visit.unresolvedExtensionIndices,
            parentheses: value.parentheses, durationTicks: visit.durationTicks,
            issue: visit.issue.map {
                switch $0 {
                case .missingFollowingNote: .missingFollowingNote
                case .unavailableNoteOccurrence: .unavailableNoteOccurrence
                case .invalidDuration: .invalidDuration
                case .invalidOffset: .invalidOffset
                case .invalidStaff: .invalidStaff
                case .unrepresentablePosition: .unrepresentablePosition
                }
            }, hasUnsupportedDeclaration: value.hasUnsupportedDeclaration,
            isPrintObjectVisible: visit.declaration.isPrintObjectVisible,
            hasUnsupportedVisibility: visit.declaration.hasUnsupportedVisibility,
            isPrintSpacingPreserved: value.isPrintSpacingPreserved,
            hasUnsupportedPrintSpacing: value.hasUnsupportedPrintSpacing)
    }
    static func figureSymbol(_ value: MusicXMLFiguredBass.Symbol) -> ScoreFiguredBass.Symbol {
        let kind: ScoreFiguredBass.Symbol.Kind = switch value.kind {
        case let .text(text): .text(text)
        case let .accidental(value): .accidental(accidental(value))
        case .plus: .plus
        case .overstrike(.slash): .overstrike(.slash)
        case .overstrike(.backSlash): .overstrike(.backSlash)
        case .overstrike(.vertical): .overstrike(.vertical)
        }
        return .init(kind: kind, style: style(value.style))
    }
}
