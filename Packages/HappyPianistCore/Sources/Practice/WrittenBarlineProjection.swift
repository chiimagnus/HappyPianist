import Foundation
import MusicCore
import MusicXML

/// Project actual visits to written barlines, not repeat traversal directives.
enum WrittenBarlineProjection {
    typealias Mark = ScoreNotationProjection.Mark

    static func barlines(from events: [MusicXMLWrittenBarline],
                         displayStaff: (String) -> Int?) -> [ScoreWrittenBarline] {
        events.map { event in
            let style = event.element.children.first { $0.name == "bar-style" }
            let repeatElement = event.element.children.first { $0.name == "repeat" }
            return .init(
                measureOccurrenceID: event.measureOccurrenceID,
                sourceOrdinal: event.sourceOrdinal, tick: event.tick,
                staff: displayStaff(event.sourceMeasureID.partID),
                locationToken: event.locationToken, styleToken: style?.text,
                colorToken: style?.attributes["color"],
                repeatDirection: repeatElement?.attributes["direction"].flatMap(ScoreWrittenBarline.RepeatDirection.init(rawValue:)),
                repeatWingToken: repeatElement?.attributes["winged"], editorial: event.editorial
            )
        }
    }

    static func lineContinuations(from events: [MusicXMLWrittenBarline],
                                  displayStaff: (String) -> Int?) -> [ScoreBarlineLineContinuation] {
        events.flatMap { event in
            event.element.children.enumerated().compactMap { index, child in
                guard child.name == "wavy-line" else { return nil }
                return .init(measureOccurrenceID: event.measureOccurrenceID,
                    barlineOrdinal: event.sourceOrdinal, elementOrdinal: index,
                    tick: event.tick, displayStaff: displayStaff(event.sourceMeasureID.partID),
                    attributes: child.attributes, editorial: event.editorial)
            }
        }
    }

    private static func endingEndpoint(event: MusicXMLWrittenBarline, index: Int,
                                       child: MusicXMLWrittenElement, displayStaff: (String) -> Int?) -> ScoreWrittenEndingEndpoint {
        .init(measureOccurrenceID: event.measureOccurrenceID, barlineOrdinal: event.sourceOrdinal,
              elementOrdinal: index, tick: event.tick, displayStaff: displayStaff(event.sourceMeasureID.partID) ?? 1,
              text: child.text, attributes: child.attributes, editorial: event.editorial)
    }

    static func endingPairing(source: MusicXMLScore, performed: MusicXMLScore,
                              displayStaff: (String) -> Int?) -> ScoreEndingPairing {
        func endpoints(_ score: MusicXMLScore) -> [ScoreWrittenEndingEndpoint] {
            score.writtenBarlines.flatMap { event in
                event.element.children.enumerated().compactMap { index, child in
                    guard child.name == "ending" else { return nil }
                    return endingEndpoint(event: event, index: index, child: child, displayStaff: displayStaff)
                }
            }
        }
        return .init(source: endpoints(source), performed: endpoints(performed), measures: performed.measures)
    }

    static func marks(from events: [MusicXMLWrittenBarline],
                      displayStaff: (String) -> Int?) -> [Mark] {
        events.flatMap { event -> [Mark] in
            let measure = event.sourceMeasureID
            let id = "barline-\(measure.partID)-\(measure.sourceMeasureIndex)-\(event.measureOccurrenceID.occurrenceIndex)-\(event.sourceOrdinal)"
            return event.element.children.enumerated().compactMap { index, child in
                switch child.name {
                case "repeat":
                    guard let direction = child.attributes["direction"].flatMap(ScoreWrittenBarline.RepeatDirection.init(rawValue:)) else { return nil }
                    return Mark(id: "\(id)-\(index)", tick: event.tick,
                                staff: displayStaff(measure.partID), voice: nil,
                                kind: direction == .forward ? .repeatForward : .repeatBackward,
                                text: nil, placementToken: nil)
                case "ending":
                    let endpoint = endingEndpoint(event: event, index: index, child: child, displayStaff: displayStaff)
                    guard endpoint.isPrinted else { return nil }
                    let kind: Mark.Kind
                    switch endpoint.role {
                    case .start: kind = .endingStart
                    case .stop: kind = .endingStop
                    case .discontinue: kind = .endingDiscontinue
                    case nil: return nil
                    }
                    // Endpoint marks are collision/spacing anchors, never rendered
                    // as a second source of ending lines.
                    return Mark(id: endpoint.markID, tick: endpoint.tick,
                                staff: endpoint.attributes["system"] == "only-top" ? 1 : endpoint.displayStaff,
                                voice: nil, kind: kind, text: endpoint.label,
                                placementToken: "above")
                case "segno", "coda":
                    let name = child.attributes["smufl"] ?? child.name
                    guard name.hasPrefix(child.name) else { return nil }
                    return Mark(id: "\(id)-\(index)", tick: event.tick,
                                staff: displayStaff(measure.partID) ?? 1, voice: nil,
                                kind: .symbol, text: name, placementToken: "above",
                                writtenPoint: .init(owner: .barline(measure: event.measureOccurrenceID, ordinal: event.sourceOrdinal),
                                    sourceElementOrdinal: index, horizontalOriginTick: event.tick,
                                    attributes: child.attributes, runs: [.symbol(name)], editorial: event.editorial))
                case "fermata":
                    let appearance = ScoreFermataAppearance(shapeToken: child.text, attributes: child.attributes)
                    guard appearance.isRenderable, let orientation = appearance.orientation else { return nil }
                    let upright = orientation == .upright
                    return Mark(id: "\(id)-\(index)", tick: event.tick,
                                staff: displayStaff(measure.partID) ?? (upright ? 1 : 2), voice: nil,
                                kind: .fermata, text: nil, placementToken: upright ? "above" : "below",
                                fermataAppearance: appearance,
                                writtenPoint: .init(owner: .barline(measure: event.measureOccurrenceID, ordinal: event.sourceOrdinal),
                                    sourceElementOrdinal: index, horizontalOriginTick: event.tick,
                                    attributes: child.attributes, runs: [.fermata], editorial: event.editorial))
                default:
                    return nil
                }
            }
        }
    }
}
