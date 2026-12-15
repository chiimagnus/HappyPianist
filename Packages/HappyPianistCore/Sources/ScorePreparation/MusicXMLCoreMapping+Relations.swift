import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func wedgeKind(_ value: MusicXMLWedgeKind) -> ScoreWedgeKind {
        switch value {
        case .crescendoStart: .crescendoStart; case .diminuendoStart: .diminuendoStart
        case .stop: .stop; case .continue: .continue
        case let .unsupported(token): .unsupported(token)
        }
    }

    static func wedge(_ value: MusicXMLWedgeEvent) -> ScoreWedgeEvent {
        .init(sourceID: value.sourceID.map(directionID), performedOccurrenceIndex: value.performedOccurrenceIndex,
              sourceElementOrdinal: value.sourceElementOrdinal,
              tick: value.tick, writtenTick: value.writtenTick, kind: wedgeKind(value.kind),
              scope: scope(value.scope), voiceToken: value.voiceToken,
              appearance: .init(line: line(value.appearance.line), spread: value.appearance.spread,
                                niente: value.appearance.niente, sourceElementID: value.appearance.sourceElementID),
              editorial: value.editorial.map(editorial))
    }

    static func wedgePairing(_ value: MusicXMLWedgePairing) -> ScoreWedgePairing {
        .init(spans: value.spans.map {
            .init(startIndex: $0.startIndex, continuationIndices: $0.continuationIndices, stopIndex: $0.stopIndex)
        }, issues: value.issues.map {
            let reason: ScoreWedgePairing.Issue.Reason = switch $0.reason {
            case .invalidNumber: .invalidNumber; case .unsupportedType: .unsupportedType
            case .replacedStart: .replacedStart; case .missingStop: .missingStop
            case .missingStart: .missingStart; case .orphanContinuation: .orphanContinuation
            case .ambiguousEndpoint: .ambiguousEndpoint
            }
            return .init(index: $0.index, reason: reason)
        })
    }

    static func curveKind(_ value: MusicXMLCurvePairing.Kind) -> ScoreCurvePairing.Kind {
        switch value { case .tie: .tie; case .slur: .slur }
    }

    static func curveEndpoint(_ value: MusicXMLCurvePairing.Endpoint) -> ScoreCurvePairing.Endpoint {
        .init(kind: curveKind(value.kind), sourceNoteID: noteID(value.sourceNoteID),
              sourceID: value.sourceID.map(notationID), ordinal: value.ordinal,
              numberToken: value.numberToken, tick: value.tick, isGrace: value.isGrace,
              role: value.role.map {
                  switch $0 {
                  case .start: .start; case .stop: .stop; case .continuation: .continuation; case .letRing: .letRing
                  }
              }, appearance: curve(value.appearance), isVisible: value.isVisible,
              editorial: value.editorial.map(editorial), isEditorialReference: value.isEditorialReference)
    }

    static func curveSpan(_ value: MusicXMLCurvePairing.Span) -> ScoreCurvePairing.Span {
        .init(kind: curveKind(value.kind), endpoints: value.endpoints.map(curveEndpoint))
    }

    static func doubleTremoloEndpoint(_ value: MusicXMLDoubleTremoloPairing.Endpoint) -> ScoreDoubleTremoloPairing.Endpoint {
        .init(sourceNoteID: noteID(value.sourceNoteID), notation: performanceNotation(value.notation),
              isVisible: value.isVisible, isEditorialReference: value.isEditorialReference)
    }

    static func doubleTremoloSpan(_ value: MusicXMLDoubleTremoloPairing.Span) -> ScoreDoubleTremoloPairing.Span {
        .init(startChordID: noteID(value.startChordID), stopChordID: noteID(value.stopChordID),
              startTick: value.startTick, stopTick: value.stopTick, strokes: value.strokes,
              startEndpoints: value.startEndpoints.map(doubleTremoloEndpoint),
              stopEndpoints: value.stopEndpoints.map(doubleTremoloEndpoint))
    }

    static func noteLineEndpoint(_ value: MusicXMLNoteLinePairing.Endpoint) -> ScoreNoteLinePairing.Endpoint {
        .init(sourceNoteID: noteID(value.sourceNoteID), notation: performanceNotation(value.notation),
              tick: value.tick, isVisible: value.isVisible, isEditorialReference: value.isEditorialReference)
    }

    static func barlineContinuation(_ value: MusicXMLBarlineLineContinuation, displayStaff: Int?) -> ScoreBarlineLineContinuation {
        let location: ScoreWrittenBarline.Location = switch value.location {
        case .left: .left; case .middle: .middle; case .right: .right
        }
        return .init(measureOccurrenceID: measureOccurrence(value.measureOccurrenceID),
              barlineOrdinal: value.barlineOrdinal, elementOrdinal: value.elementOrdinal,
              tick: value.tick, displayStaff: displayStaff, appearance: line(value.content.style),
              editorial: value.editorial.map(editorial),
              location: location,
              sourceElementPath: value.sourceReference?.partwiseElementPath)
    }

    static func noteLineSpan(_ value: MusicXMLNoteLinePairing.Span,
                             displayStaff: (MusicXMLScope) throws -> Int) throws -> ScoreNoteLinePairing.Span {
        try .init(kind: noteLineKind(value.kind), endpoints: value.endpoints.map(noteLineEndpoint),
              barlineContinuations: value.barlineContinuations.map {
                  barlineContinuation($0, displayStaff: try displayStaff(.init(partID: $0.sourceID.measure.partID)))
              })
    }

    static func nonArpeggiatePairing(_ value: MusicXMLNonArpeggiatePairing) -> ScoreNonArpeggiatePairing {
        .init(spans: value.spans.map { .init(top: nonArpeggiate($0.top), bottom: nonArpeggiate($0.bottom)) },
              invalidEndpoints: value.invalidEndpoints.map(nonArpeggiate))
    }

    static func directionLineEndpoint(_ value: MusicXMLDirectionLineEndpoint,
                                      displayStaff: Int) -> ScoreDirectionLineEndpoint {
        let content = value.content
        let family: ScoreDirectionLineEndpoint.Family = switch content.family {
        case .pedal: .pedal; case .octaveShift: .octaveShift; case .bracket: .bracket; case .dashes: .dashes
        }
        let role: ScoreDirectionLineEndpoint.Role? = content.role.map {
            switch $0 { case .start: .start; case .continuation: .continuation; case .stop: .stop }
        }
        let action: ScoreDirectionLineEndpoint.PedalAction? = content.pedalAction.map {
            switch $0 {
            case .start: .start; case .sostenuto: .sostenuto; case .resume: .resume
            case .change: .change; case .continuation: .continuation; case .stop: .stop; case .discontinue: .discontinue
            }
        }
        let end: ScoreDirectionLineEndpoint.LineEnd? = content.lineEnd.map {
            switch $0 { case .up: .up; case .down: .down; case .both: .both; case .arrow: .arrow; case .none: .none }
        }
        var appearance = line(content.style)
        appearance.style.placement = value.placement.map(placement)
        if value.hasPlacement { appearance.style.declaredFields.insert(.placement) }
        return .init(occurrenceID: directionOccurrence(value.occurrenceID), elementOrdinal: value.elementOrdinal,
                     family: family, role: role, tick: value.tick, measureStartTick: value.measureStartTick,
                     scope: scope(value.scope), voiceToken: value.voiceToken, displayStaff: displayStaff,
                     appearance: appearance, pedalAction: action,
                     octaveDirection: content.octaveDirection.map { $0 == .up ? .up : .down },
                     printsLine: content.printsLine, lineEnd: end, endLength: content.endLength,
                     editorial: value.editorial.map(editorial),
                     sourceLocation: sourceLocation(.init(sourceMeasureID: value.occurrenceID.sourceID.measureID,
                         occurrenceIndex: value.occurrenceID.occurrenceIndex), value.sourceReference))
    }

    static func directionLinePairing(_ value: MusicXMLDirectionLinePairing,
                                     displayStaff: (MusicXMLScope) throws -> Int) throws -> ScoreDirectionLinePairing {
        func endpoint(_ value: MusicXMLDirectionLineEndpoint) throws -> ScoreDirectionLineEndpoint {
            directionLineEndpoint(value, displayStaff: try displayStaff(value.scope))
        }
        return try .init(sourceSpans: value.sourceSpans.map { try .init(endpoints: $0.endpoints.map(endpoint)) },
                     performedSpans: value.performedSpans.map { try .init(endpoints: $0.endpoints.map(endpoint)) },
                     unresolvedSourceEndpoints: value.unresolvedSourceEndpoints.map(endpoint))
    }

    static func systemDisplay(_ value: MusicXMLSystemDisplay) -> ScoreSystemDisplay {
        switch value { case .onlyTop: .onlyTop; case .alsoTop: .alsoTop; case .onlyBottom: .onlyBottom; case .alsoBottom: .alsoBottom }
    }

    static func endingEndpoint(_ value: MusicXMLEndingEndpoint, displayStaff: Int) -> ScoreWrittenEndingEndpoint {
        let content = value.content
        return .init(measureOccurrenceID: measureOccurrence(value.measureOccurrenceID),
                     barlineOrdinal: value.barlineOrdinal, elementOrdinal: value.elementOrdinal,
                     tick: value.tick, displayStaff: displayStaff,
                     role: content.role.map { switch $0 { case .start: .start; case .stop: .stop; case .discontinue: .discontinue } },
                     label: content.label, style: style(content.style), isPrinted: content.isPrinted,
                     systemDisplay: content.systemDisplay.map(systemDisplay), endLength: content.endLength,
                     textX: content.textX, textY: content.textY, editorial: value.editorial.map(editorial))
    }

    static func endingPairing(_ value: MusicXMLEndingPairing,
                              displayStaff: (MusicXMLScope) throws -> Int) throws -> ScoreEndingPairing {
        func endpoint(_ value: MusicXMLEndingEndpoint) throws -> ScoreWrittenEndingEndpoint {
            endingEndpoint(value, displayStaff: try displayStaff(.init(partID: value.sourceKey.measure.partID)))
        }
        return try .init(sourceSpans: value.sourceSpans.map { try .init(start: endpoint($0.start), end: endpoint($0.end)) },
                     performedSpans: value.performedSpans.map { try .init(start: endpoint($0.start), end: endpoint($0.end)) },
                     unresolvedSourceEndpoints: value.unresolvedSourceEndpoints.map(endpoint))
    }
}
