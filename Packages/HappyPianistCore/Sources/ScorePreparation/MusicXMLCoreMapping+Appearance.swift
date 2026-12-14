import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func noteheadShape(_ value: MusicXMLNoteheadShape) -> ScoreNoteheadShape {
        switch value {
        case .normal: .normal
        case .none: .none
        case .diamond: .diamond
        case .square: .square
        case .rectangle: .rectangle
        case .cluster: .cluster
        case .x: .x
        case .cross: .cross
        case .circleX: .circleX
        case .triangle: .triangle
        case .invertedTriangle: .invertedTriangle
        case .leftTriangle: .leftTriangle
        case .circled: .circled
        case .slashed: .slashed
        case .backSlashed: .backSlashed
        case .arrowUp: .arrowUp
        case .arrowDown: .arrowDown
        case .slash: .slash
        case .circleDot: .circleDot
        case .shapeDo: .shapeDo
        case .shapeRe: .shapeRe
        case .shapeMi: .shapeMi
        case .shapeFa: .shapeFa
        case .shapeFaUp: .shapeFaUp
        case .shapeSo: .shapeSo
        case .shapeLa: .shapeLa
        case .shapeTi: .shapeTi
        }
    }

    static func accidentalKind(_ value: MusicXMLAccidentalKind) -> ScoreAccidentalKind {
        switch value {
        case .sharp: .sharp
        case .flat: .flat
        case .natural: .natural
        case .doubleSharp: .doubleSharp
        case .sharpSharp: .sharpSharp
        case .doubleFlat: .doubleFlat
        case .tripleSharp: .tripleSharp
        case .tripleFlat: .tripleFlat
        case .naturalSharp: .naturalSharp
        case .naturalFlat: .naturalFlat
        case .quarterSharp: .quarterSharp
        case .quarterFlat: .quarterFlat
        case .threeQuarterSharp: .threeQuarterSharp
        case .threeQuarterFlat: .threeQuarterFlat
        case .sharpUp: .sharpUp
        case .sharpDown: .sharpDown
        case .flatUp: .flatUp
        case .flatDown: .flatDown
        case .naturalUp: .naturalUp
        case .naturalDown: .naturalDown
        case .doubleSharpUp: .doubleSharpUp
        case .doubleSharpDown: .doubleSharpDown
        case .doubleFlatUp: .doubleFlatUp
        case .doubleFlatDown: .doubleFlatDown
        case .arrowUp: .arrowUp
        case .arrowDown: .arrowDown
        case .slashQuarterSharp: .slashQuarterSharp
        case .slashSharp: .slashSharp
        case .slashFlat: .slashFlat
        case .doubleSlashFlat: .doubleSlashFlat
        case .sharp1: .sharp1
        case .sharp2: .sharp2
        case .sharp3: .sharp3
        case .sharp5: .sharp5
        case .flat1: .flat1
        case .flat2: .flat2
        case .flat3: .flat3
        case .flat4: .flat4
        case .sori: .sori
        case .koron: .koron
        }
    }

    static func accidental(_ value: MusicXMLAccidental) -> ScoreWrittenAccidental? {
        .init(kind: value.kind.map(accidentalKind) ?? .unsupported, smuflName: value.smuflName)
    }

    static func explicitAccidental(_ value: MusicXMLAccidental) -> ScoreExplicitAccidental {
        guard value.isExplicit else { return .absent }
        return accidental(value).map(ScoreExplicitAccidental.symbol) ?? .unsupported
    }

    static func textRun(_ value: MusicXMLNoteheadTextRun) -> ScoreNoteheadTextRun {
        .init(kind: value.kind == .displayText ? .displayText : .accidentalText,
            text: value.text, style: style(value.style),
            writtenAccidental: value.accidental.flatMap(accidental))
    }

    static func editorialAnnotation(_ value: MusicXMLEditorial.Annotation) -> ScoreEditorial.Annotation {
        .init(text: value.text, style: style(value.style), isReference: value.reference == true,
            display: .init(parenthesized: value.parentheses, bracketed: value.bracket,
                size: value.size.map(noteSize), hasSize: value.hasSize,
                hasParenthesized: value.hasParentheses, hasBracketed: value.hasBracket))
    }

    static func editorial(_ value: MusicXMLEditorial) -> ScoreEditorial {
        .init(footnote: value.footnote.map(editorialAnnotation), level: value.level.map(editorialAnnotation),
            inheritedLevels: value.inheritedLevels.map(editorialAnnotation))
    }

    static func lyricVerse(_ value: MusicXMLWrittenLyric.Verse) -> ScoreWrittenLyric.Verse {
        .init(number: value.number, name: value.name)
    }

    static func syllabic(_ value: MusicXMLWrittenLyric.Syllabic) -> ScoreWrittenLyric.Syllabic {
        switch value { case .single: .single; case .begin: .begin; case .middle: .middle; case .end: .end }
    }

    static func lyricExtension(_ value: MusicXMLWrittenLyric.Extension) -> ScoreWrittenLyric.Extension {
        switch value {
        case .start: .start; case .continuation: .continuation; case .stop: .stop; case .automatic: .automatic
        }
    }

    static func lyricComponent(_ value: MusicXMLWrittenLyric.Component) -> ScoreWrittenLyric.Component {
        let kind: ScoreWrittenLyric.Component.Kind = switch value.kind {
        case .text: .text
        case .elision: .elision
        case let .syllabic(value): .syllabic(value.map(syllabic))
        case let .extend(value): .extend(value.map(lyricExtension))
        case .endLine: .endLine
        case .endParagraph: .endParagraph
        case .unsupported: .unsupported
        }
        return .init(kind: kind, text: value.text, style: style(value.style))
    }

    static func lyric(_ value: MusicXMLWrittenLyric) -> ScoreWrittenLyric {
        .init(verse: lyricVerse(value.verse), declaredVerse: lyricVerse(value.declaredVerse),
            initialSyllabic: value.initialSyllabic.map(syllabic), finalSyllabic: value.finalSyllabic.map(syllabic),
            style: style(value.style), components: value.components.map(lyricComponent),
            isPrintObjectVisible: value.isPrintObjectVisible, timeOnlyPasses: value.timeOnlyPasses,
            editorial: value.editorial.map(editorial))
    }

    static func fingeringOption(_ value: MusicXMLFingeringOption) -> ScoreFingeringOption {
        switch value {
        case .unspecified: .unspecified
        case .enabled: .enabled
        case .disabled: .disabled
        case let .unsupported(token): .unsupported(sourceToken: token)
        }
    }

    static func fingeringHand(_ value: MusicXMLFingeringHand) -> ScoreFingeringHand {
        switch value {
        case .unspecified: .unspecified
        case .left: .left
        case .right: .right
        case let .unsupported(token): .unsupported(sourceToken: token)
        }
    }

    static func fingering(_ value: MusicXMLFingering) -> ScoreFingering {
        .init(sourceID: value.sourceID.map(fingeringID), text: value.text,
            substitution: fingeringOption(value.substitution), alternate: fingeringOption(value.alternate),
            placementToken: value.placementToken, hand: fingeringHand(value.hand), provenance: .score)
    }

    static func fingeringAppearance(_ value: MusicXMLFingeringAppearance) -> ScoreFingeringAppearance {
        .init(style: style(value.style), isPrintObjectVisible: value.isPrintObjectVisible,
            resolvedPlacement: value.resolvedPlacement.map(placement))
    }

    static func writtenFingering(_ value: MusicXMLFingering) -> ScoreWrittenFingering {
        .init(fingering: fingering(value), appearance: fingeringAppearance(value.appearance))
    }

    static func nonArpeggiate(_ value: MusicXMLNonArpeggiate) -> ScoreNonArpeggiate {
        .init(sourceID: notationID(value.sourceID), end: value.end.map { $0 == .top ? .top : .bottom },
            style: style(value.style), isPrintObjectVisible: value.isPrintObjectVisible)
    }

    static func articulation(_ value: MusicXMLArticulation) -> ScoreArticulation {
        switch value {
        case .staccato: .staccato; case .accent: .accent; case .tenuto: .tenuto
        case .marcato: .marcato; case .staccatissimo: .staccatissimo; case .detachedLegato: .detachedLegato
        }
    }

    static func writtenArticulation(_ value: MusicXMLWrittenArticulation) -> ScoreWrittenArticulation {
        switch value {
        case .accent: .accent
        case .strongAccentUp: .strongAccentUp
        case .strongAccentDown: .strongAccentDown
        case .staccato: .staccato
        case .tenuto: .tenuto
        case .detachedLegato: .detachedLegato
        case .staccatissimo: .staccatissimo
        case .spiccato: .spiccato
        case .stress: .stress
        case .unstress: .unstress
        case .softAccent: .softAccent
        case .breathComma: .breathComma
        case .breathTick: .breathTick
        case .breathUpbow: .breathUpbow
        case .breathSalzedo: .breathSalzedo
        case .caesuraNormal: .caesuraNormal
        case .caesuraThick: .caesuraThick
        case .caesuraShort: .caesuraShort
        case .caesuraCurved: .caesuraCurved
        case .caesuraSingle: .caesuraSingle
        case .scoop: .scoop
        case .plop: .plop
        case .doit: .doit
        case .falloff: .falloff
        }
    }

    static func articulationAppearance(_ value: MusicXMLArticulationAppearance) -> ScoreArticulationAppearance {
        .init(sourceID: value.sourceID.map(notationID), writtenArticulation: value.writtenArticulation.map(writtenArticulation),
            style: style(value.style), isPrintObjectVisible: value.isPrintObjectVisible,
            editorial: value.editorial.map(editorial), pitchGesture: value.pitchGesture.map(pitchGesture))
    }

    static func pitchGesture(_ value: MusicXMLPitchGestureAppearance) -> ScorePitchGestureAppearance {
        let shape: ScorePitchGestureAppearance.Shape? = value.shape.map {
            switch $0 { case .straight: .straight; case .curved: .curved }
        }
        let length: ScorePitchGestureAppearance.Length? = value.length.map {
            switch $0 { case .short: .short; case .medium: .medium; case .long: .long }
        }
        return .init(shape: shape, length: length, lineType: value.lineType.map(lineType),
            dashLength: value.dashLength, spaceLength: value.spaceLength)
    }

    static func fermata(_ value: MusicXMLFermataAppearance) -> ScoreFermataAppearance {
        let shape: ScoreFermataAppearance.Shape? = value.shape.map {
            switch $0 {
            case .normal: .normal; case .angled: .angled; case .square: .square
            case .doubleAngled: .doubleAngled; case .doubleSquare: .doubleSquare
            case .doubleDot: .doubleDot; case .halfCurve: .halfCurve; case .curlew: .curlew
            }
        }
        return .init(shape: shape, orientation: value.orientation.map { $0 == .upright ? .upright : .inverted },
            style: style(value.style), isPrintObjectVisible: value.isPrintObjectVisible)
    }

    static func noteAppearance(_ value: MusicXMLNoteAppearance) -> ScoreNoteAppearance {
        let notehead = value.notehead
        let accidental = value.accidental
        return .init(notehead: .init(shape: value.noteheadShape.map(noteheadShape), smuflName: notehead.smuflName),
            noteheadStyle: style(notehead), noteheadTextRuns: value.noteheadTextRuns.map(textRun),
            accidental: explicitAccidental(accidental), accidentalStyle: style(accidental.style),
            restDisplayPosition: value.restDisplayPosition.map { .init(step: $0.step, octave: $0.octave) },
            noteTypeSize: value.noteTypeSize.map(noteSize), nonArpeggiates: value.nonArpeggiates.map(nonArpeggiate),
            articulationAppearances: value.articulationAppearances.map(articulationAppearance),
            noteStyle: style(value.note), dotStyles: value.dots.map(style), stemStyle: style(value.stem),
            lyrics: value.lyrics.map(lyric), editorial: value.editorial.map(editorial),
            notationEditorial: value.notationEditorial.mapValues(editorial),
            printDots: value.printDots, printLyrics: value.printLyrics, printLedgerLines: value.printLedgerLines,
            reservesInvisibleSpacing: value.reservesInvisibleSpacing, filled: value.filled,
            noteheadParenthesized: value.noteheadParenthesized,
            accidentalParenthesized: accidental.parentheses, accidentalBracketed: accidental.bracket)
    }
}
