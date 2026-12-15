import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func pointRun(_ value: MusicXMLPointRun) -> ScoreWrittenPointMark.Run {
        switch value {
        case let .text(text, appearance): .text(text, style: style(appearance))
        case let .dynamic(text): .dynamic(text)
        case let .beat(beat): .beat(noteType(beat.noteType), dots: beat.dotCount)
        case let .rhythm(value): .rhythm(metronomeRhythm(value))
        case let .metronomeArrow(isLeading): .metronomeArrow(isLeading: isLeading)
        case let .symbol(name): .symbol(name)
        case let .image(value): .image(image(value))
        case let .harmonic(value): .harmonic(harmonic(value))
        case let .technicalArrow(value): .technicalArrow(technicalArrow(value))
        case let .technicalSign(value): .technicalSign(technicalSign(value))
        case let .principalVoice(value): .principalVoice(principalVoice(value))
        case let .staffDivide(value): .staffDivide(staffDivide(value))
        case let .octaveShift(size, direction, continuation):
            .octaveShift(size: size, direction: direction == .up ? .up : .down, continuation: continuation)
        case .fermata: .fermata
        }
    }

    static func technicalSign(_ value: MusicXMLTechnicalSign) -> ScoreTechnicalSign {
        switch value {
        case .fingernails: .fingernails
        case .snapPizzicato: .snapPizzicato
        case .openString: .openString
        case let .stringNumber(digits): .stringNumber(digits)
        case let .stopped(name): .stopped(smuflName: name)
        case let .open(name): .open(smuflName: name)
        case let .halfMuted(name): .halfMuted(smuflName: name)
        }
    }

    static func pointMark(_ value: MusicXMLResolvedPointDirection, displayStaff: Int?, sourceLocation: ScoreSourceLocation?) -> ScoreNotationProjection.Mark {
        let event = value.declaration
        let origin: ScoreWrittenPointMark.HorizontalOrigin = switch value.point.horizontalOrigin {
        case .musicalPosition: .musicalPosition
        case .measureBoundary: .measureBoundary
        }
        let kind: ScoreNotationProjection.Mark.Kind = switch value.point.kind {
        case .text: .text; case .rehearsal: .rehearsal; case .dynamic: .dynamic; case .tempo: .tempo
        case .symbol: .symbol; case .pedalStart: .pedalStart; case .pedalStop: .pedalStop; case .pedalChange: .pedalChange
        }
        return .init(id: event.id, tick: event.tick, staff: displayStaff, voice: event.scope.voice,
                     kind: kind, text: value.point.text, placement: value.placement.map(placement),
                     writtenPoint: .init(owner: .direction(directionOccurrence(event.performedID)),
                        sourceElementOrdinal: event.sourceElementOrdinal,
                        horizontalOriginTick: origin == .musicalPosition ? event.tick : event.measureStartTick,
                        style: style(event.content.style), runs: value.point.runs.map(pointRun),
                        editorial: event.editorial.map(editorial), horizontalOrigin: origin), sourceLocation: sourceLocation)
    }

    static func notePoints(_ note: MusicXMLNoteEvent, displayStaff: Int) -> [ScoreNotationProjection.Mark] {
        guard let performedID = note.performedID else { return [] }
        let owner = noteOccurrence(performedID)
        let notations: [ScoreNotationProjection.Mark] = note.performanceNotations.compactMap { notation in
            guard notation.isPrintObjectVisible, let sourceID = notation.sourceID,
                  let content = notation.pointContent, !content.runs.isEmpty else { return nil }
            return .init(id: "\(notation.kind.rawValue):\(owner.description):\(sourceID.sourceOrdinal)",
                tick: note.tick, staff: displayStaff, voice: note.voice, kind: content.kind == .dynamic ? .dynamic : .symbol,
                text: content.text, placement: notation.placement.map(placement), attachedNoteID: owner,
                writtenPoint: .init(owner: .note(owner), sourceElementOrdinal: sourceID.sourceOrdinal,
                    horizontalOriginTick: note.tick, style: style(notation.line.style),
                    runs: content.runs.map(pointRun), editorial: notation.editorial.map(editorial)))
        }
        let articulations: [ScoreNotationProjection.Mark] = note.appearance.articulationAppearances.compactMap { appearance in
            guard appearance.isPrintObjectVisible, let sourceID = appearance.sourceID,
                  let content = appearance.pointContent, !content.runs.isEmpty else { return nil }
            return .init(id: "articulation:\(owner.description):\(sourceID.sourceOrdinal)",
                tick: note.tick, staff: displayStaff, voice: note.voice, kind: .symbol,
                text: content.text, placement: appearance.style.placement.map(placement), attachedNoteID: owner,
                writtenPoint: .init(owner: .note(owner), sourceElementOrdinal: sourceID.sourceOrdinal,
                    horizontalOriginTick: note.tick, style: style(appearance.style),
                    runs: content.runs.map(pointRun), editorial: appearance.editorial.map(editorial)))
        }
        return notations + articulations
    }

    static func barline(_ value: MusicXMLWrittenBarline, displayStaff: Int?) -> ScoreWrittenBarline {
        let content = value.content
        let location: ScoreWrittenBarline.Location = switch content.location {
        case .left: .left; case .middle: .middle; case .right: .right
        }
        let writtenStyle: ScoreWrittenBarline.Style = switch content.style {
        case .regular: .regular; case .dotted: .dotted; case .dashed: .dashed; case .heavy: .heavy
        case .lightLight: .lightLight; case .lightHeavy: .lightHeavy
        case .heavyLight: .heavyLight; case .heavyHeavy: .heavyHeavy
        case .tick: .tick; case .short: .short; case .none: .none
        }
        let wing: ScoreWrittenBarline.RepeatWing = switch content.repeatWing {
        case .none: .none; case .straight: .straight; case .curved: .curved
        case .doubleStraight: .doubleStraight; case .doubleCurved: .doubleCurved
        }
        return .init(measureOccurrenceID: measureOccurrence(value.measureOccurrenceID),
                     sourceOrdinal: value.sourceOrdinal, tick: value.tick, staff: displayStaff,
                     location: location, style: writtenStyle, hasExplicitStyle: content.hasExplicitStyle,
                     color: content.color, repeatDirection: content.repeatDirection.map { $0 == .forward ? .forward : .backward },
                     repeatWing: wing, editorial: value.editorial.map(editorial),
                     sourceElementPath: value.sourceReference?.partwiseElementPath)
    }

    static func barlineMarks(_ event: MusicXMLWrittenBarline, displayStaff: Int?) -> [ScoreNotationProjection.Mark] {
        let measure = event.sourceMeasureID
        let prefix = "barline-\(measure.partID)-\(measure.sourceMeasureIndex)-\(event.measureOccurrenceID.occurrenceIndex)-\(event.sourceOrdinal)"
        let location = sourceLocation(event.measureOccurrenceID, event.sourceReference)
        return event.content.elements.compactMap { element -> ScoreNotationProjection.Mark? in
            let id = "\(prefix)-\(element.sourceOrdinal)"
            switch element.content {
            case let .repeatMark(direction):
                guard let direction else { return nil }
                return .init(id: id, tick: event.tick, staff: displayStaff, voice: nil,
                             kind: direction == .forward ? .repeatForward : .repeatBackward,
                             text: nil, placement: nil)
            case let .ending(content):
                guard content.isPrinted, let role = content.role else { return nil }
                let kind: ScoreNotationProjection.Mark.Kind = switch role {
                case .start: .endingStart; case .stop: .endingStop; case .discontinue: .endingDiscontinue
                }
                return .init(id: id, tick: event.tick,
                             staff: content.systemDisplay == .onlyTop ? 1 : displayStaff ?? 1,
                             voice: nil, kind: kind, text: content.label, placement: .above)
            case let .symbol(name, appearance):
                return .init(id: id, tick: event.tick, staff: displayStaff ?? 1, voice: nil,
                             kind: .symbol, text: name, placement: .above,
                             writtenPoint: .init(owner: .barline(measure: measureOccurrence(event.measureOccurrenceID),
                                                                 ordinal: event.sourceOrdinal),
                                sourceElementOrdinal: element.sourceOrdinal, horizontalOriginTick: event.tick,
                                style: style(appearance), runs: [.symbol(name)], editorial: event.editorial.map(editorial)))
            case let .fermata(sourceAppearance):
                let appearance = fermata(sourceAppearance)
                guard appearance.isRenderable, let orientation = appearance.orientation else { return nil }
                let upright = orientation == .upright
                return .init(id: id, tick: event.tick, staff: displayStaff ?? (upright ? 1 : 2), voice: nil,
                             kind: .fermata, text: nil, placement: upright ? .above : .below,
                             fermataAppearance: appearance,
                             writtenPoint: .init(owner: .barline(measure: measureOccurrence(event.measureOccurrenceID),
                                                                 ordinal: event.sourceOrdinal),
                                sourceElementOrdinal: element.sourceOrdinal, horizontalOriginTick: event.tick,
                                style: appearance.style, runs: [.fermata], editorial: event.editorial.map(editorial)))
            case .wavyLine, .unsupported:
                return nil
            }
        }.map { value in
            var mark = value
            mark.sourceLocation = location
            return mark
        }
    }
}
