import MusicCore
import MusicXML

/// Product mapping consumes interpreted SDK values; no XML or source traversal is performed here.
enum MusicXMLCoreMapping {
    static func noteID(_ value: MusicXMLNoteID) -> ScoreSourceNoteID {
        .init(partID: value.partID, sourceMeasureIndex: value.sourceMeasureIndex,
            sourceMeasureNumberToken: value.sourceMeasureNumberToken, staff: value.staff,
            voice: value.voice, sourceOrdinal: value.sourceOrdinal)
    }
    static func noteOccurrence(_ value: MusicXMLNoteOccurrenceID) -> ScoreNoteOccurrenceID {
        .init(sourceID: noteID(value.sourceID), occurrenceIndex: value.occurrenceIndex)
    }
    static func measureID(_ value: MusicXMLMeasureID) -> ScoreSourceMeasureID {
        .init(partID: value.partID, sourceMeasureIndex: value.sourceMeasureIndex, sourceNumberToken: value.sourceNumberToken)
    }
    static func measureOccurrence(_ value: MusicXMLMeasureOccurrenceID) -> ScoreMeasureOccurrenceID {
        .init(sourceMeasureID: measureID(value.sourceMeasureID), occurrenceIndex: value.occurrenceIndex)
    }
    static func directionID(_ value: MusicXMLDirectionID) -> ScoreDirectionSourceID {
        .init(partID: value.partID, sourceMeasureIndex: value.sourceMeasureIndex,
            sourceMeasureNumberToken: value.sourceMeasureNumberToken, sourceOrdinal: value.sourceOrdinal)
    }
    static func directionOccurrence(_ value: MusicXMLDirectionOccurrenceID) -> ScoreDirectionOccurrenceID {
        .init(sourceID: directionID(value.sourceID), occurrenceIndex: value.occurrenceIndex)
    }
    static func notationID(_ value: MusicXMLNotationID) -> ScoreNotationSourceID {
        .init(sourceNoteID: noteID(value.sourceNoteID), sourceOrdinal: value.sourceOrdinal)
    }
    static func fingeringID(_ value: MusicXMLFingeringID) -> ScoreFingeringSourceID {
        .init(sourceNoteID: noteID(value.sourceNoteID), sourceOrdinal: value.sourceOrdinal)
    }
    static func scope(_ value: MusicXMLScope) -> ScoreEventScope {
        .init(partID: value.partID, staff: value.staff, voice: value.voice)
    }
    static func measure(_ value: MusicXMLMeasure) -> ScoreMeasureSpan {
        .init(partID: value.partID, measureNumber: value.measureNumber,
            sourceMeasureIndex: value.sourceMeasureIndex, sourceMeasureNumberToken: value.sourceMeasureNumberToken,
            occurrenceIndex: value.occurrenceIndex, startTick: value.startTick, endTick: value.endTick, repeatPass: value.repeatPass)
    }
    static func pitch(_ value: MusicXMLPitch) -> ScoreWrittenPitch? {
        guard let step = value.typedStep else { return nil }
        return .init(step: step.rawValue, octave: value.octave, alter: value.alter, accidentalToken: value.accidentalToken)
    }
    static func unpitched(_ value: MusicXMLUnpitched) -> ScoreUnpitchedDisplay {
        switch value.position {
        case .staffMiddle: .staffMiddle
        case let .display(step, octave): .display(step: step.rawValue, octave: octave)
        case nil: .unsupported
        }
    }
    static func noteType(_ value: MusicXMLNoteType) -> ScoreNoteType {
        switch value {
        case .maxima: .maxima
        case .long: .long
        case .breve: .breve
        case .whole: .whole
        case .half: .half
        case .quarter: .quarter
        case .eighth: .eighth
        case .sixteenth: .sixteenth
        case .thirtySecond: .thirtySecond
        case .sixtyFourth: .sixtyFourth
        case .oneHundredTwentyEighth: .oneHundredTwentyEighth
        case .twoHundredFiftySixth: .twoHundredFiftySixth
        case .fiveHundredTwelfth: .fiveHundredTwelfth
        case .oneThousandTwentyFourth: .oneThousandTwentyFourth
        }
    }
    static func timeModification(_ value: MusicXMLTimeModification) -> ScoreTimeModification {
        .init(actualNotes: value.actualNotes, normalNotes: value.normalNotes,
            normalType: value.normalType.map(noteType), hasNormalType: value.hasNormalType,
            normalDotCount: value.normalDotCount)
    }
    static func rhythm(_ note: MusicXMLNoteEvent) -> ScoreWrittenRhythm? {
        guard let value = note.writtenRhythm,
              !(note.isMeasureRest && value.noteType == nil
                && value.dotCount == 0 && value.timeModification == nil) else { return nil }
        let duration = value.noteType == nil && !note.isGrace ? value.duration.units.map {
            ScoreWrittenRhythm.Duration(units: $0, unitsPerQuarter: value.duration.divisions.unitsPerQuarter)
        } : nil
        return .init(noteType: value.noteType.map(noteType), dotCount: value.dotCount,
            timeModification: value.timeModification.map(timeModification), omittedTypeDuration: duration)
    }
    static func rhythm(_ value: MusicXMLBeatUnit) -> ScoreWrittenRhythm {
        .init(noteType: noteType(value.noteType), dotCount: value.dotCount)
    }
    static func placement(_ value: MusicXMLPlacement) -> ScorePlacement {
        switch value {
        case .above: .above; case .below: .below
        case let .unsupported(token): .unsupported(token)
        }
    }
    static func horizontalAlignment(_ value: MusicXMLHorizontalAlignment) -> ScoreHorizontalAlignment {
        switch value { case .left: .left; case .center: .center; case .right: .right }
    }
    static func verticalAlignment(_ value: MusicXMLVerticalAlignment) -> ScoreVerticalAlignment {
        switch value { case .top: .top; case .middle: .middle; case .bottom: .bottom; case .baseline: .baseline }
    }
    static func fontSize(_ value: MusicXMLFontSize) -> ScoreFontSize {
        switch value {
        case let .points(points): .points(points)
        case let .relative(size):
            switch size {
            case .xxSmall: .relative(.xxSmall); case .xSmall: .relative(.xSmall)
            case .small: .relative(.small); case .medium: .relative(.medium)
            case .large: .relative(.large); case .xLarge: .relative(.xLarge); case .xxLarge: .relative(.xxLarge)
            }
        }
    }
    static func enclosure(_ value: MusicXMLTextEnclosure) -> ScoreTextEnclosure {
        switch value {
        case .rectangle: .rectangle; case .square: .square; case .oval: .oval; case .circle: .circle
        case .bracket: .bracket; case .invertedBracket: .invertedBracket; case .triangle: .triangle
        case .diamond: .diamond; case .pentagon: .pentagon; case .hexagon: .hexagon; case .heptagon: .heptagon
        case .octagon: .octagon; case .nonagon: .nonagon; case .decagon: .decagon; case .none: .none
        }
    }
    static func textDirection(_ value: MusicXMLTextDirection) -> ScoreTextDirection {
        switch value {
        case .leftToRight: .leftToRight; case .rightToLeft: .rightToLeft
        case .leftToRightOverride: .leftToRightOverride; case .rightToLeftOverride: .rightToLeftOverride
        }
    }
    static func style(_ value: MusicXMLStyle) -> ScoreWrittenStyle {
        let declaredFields = value.declaredFields
        guard !declaredFields.isEmpty else { return .init() }
        let position = value.position
        return .init(position: .init(defaultX: position.defaultX, defaultY: position.defaultY,
            relativeX: position.relativeX, relativeY: position.relativeY),
            color: value.color, placement: value.placement.map(placement),
            fontFamilies: value.fontFamilies, fontSize: value.fontSize.map(fontSize),
            fontStyle: value.fontStyle.map { $0 == .italic ? .italic : .normal },
            fontWeight: value.fontWeight.map { $0 == .bold ? .bold : .normal },
            justification: value.justification.map(horizontalAlignment),
            horizontalAlignment: value.horizontalAlignment.map(horizontalAlignment),
            verticalAlignment: value.verticalAlignment.map(verticalAlignment), enclosure: value.enclosure.map(enclosure),
            letterSpacing: value.letterSpacing, lineHeight: value.lineHeight, rotation: value.rotation,
            underline: value.underline, overline: value.overline, lineThrough: value.lineThrough,
            preservesWhitespace: value.preservesWhitespace, language: value.language,
            textDirection: value.textDirection.map(textDirection),
            symbolSize: value.symbolSize.map(noteSize), smuflName: value.smuflName,
            declaredFields: Set(declaredFields.map(styleField)))
    }
    static func styleField(_ value: MusicXMLStyle.Field) -> ScoreWrittenStyle.Field {
        switch value {
        case .defaultX: .defaultX
        case .defaultY: .defaultY
        case .relativeX: .relativeX
        case .relativeY: .relativeY
        case .color: .color
        case .placement: .placement
        case .fontFamilies: .fontFamilies
        case .fontSize: .fontSize
        case .fontStyle: .fontStyle
        case .fontWeight: .fontWeight
        case .justification: .justification
        case .horizontalAlignment: .horizontalAlignment
        case .verticalAlignment: .verticalAlignment
        case .enclosure: .enclosure
        case .letterSpacing: .letterSpacing
        case .lineHeight: .lineHeight
        case .rotation: .rotation
        case .underline: .underline
        case .overline: .overline
        case .lineThrough: .lineThrough
        case .preservesWhitespace: .preservesWhitespace
        case .language: .language
        case .textDirection: .textDirection
        case .smuflName: .smuflName
        case .symbolSize: .symbolSize
        }
    }
    static func lineField(_ value: MusicXMLLineStyle.Field) -> ScoreLineAppearance.Field {
        switch value {
        case .lineType: .lineType
        case .dashLength: .dashLength
        case .spaceLength: .spaceLength
        }
    }
    static func lineType(_ value: MusicXMLLineType) -> ScoreWrittenLineType {
        switch value { case .solid: .solid; case .dashed: .dashed; case .dotted: .dotted; case .wavy: .wavy }
    }
    static func line(_ value: MusicXMLLineStyle) -> ScoreLineAppearance {
        .init(style: style(value.style), lineType: value.lineType.map(lineType),
            dashLength: value.dashLength, spaceLength: value.spaceLength,
            declaredFields: Set(value.declaredFields.map(lineField)))
    }
    static func curve(_ value: MusicXMLCurveStyle) -> ScoreCurveAppearance {
        .init(line: line(value.line), isOver: value.isOver,
            controlX: value.controlX, controlY: value.controlY, secondControlX: value.secondControlX,
            secondControlY: value.secondControlY)
    }
    static func noteSize(_ value: MusicXMLNoteSize) -> ScoreNoteSize {
        switch value { case .full: .full; case .cue: .cue; case .graceCue: .graceCue; case .large: .large }
    }
}
