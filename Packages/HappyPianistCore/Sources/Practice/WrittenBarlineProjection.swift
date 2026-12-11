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
                repeatDirection: repeatElement?.attributes["direction"].flatMap(ScoreWrittenBarline.RepeatDirection.init(rawValue:))
            )
        }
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
                    guard child.attributes["print-object"] != "no" else { return nil }
                    let kind: Mark.Kind
                    switch child.attributes["type"] {
                    case "start": kind = .endingStart
                    case "stop": kind = .endingStop
                    case "discontinue": kind = .endingDiscontinue
                    default: return nil
                    }
                    let label = child.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    return Mark(id: "\(id)-\(index)", tick: event.tick, staff: 1,
                                voice: nil, kind: kind,
                                text: label.isEmpty ? child.attributes["number"] : label,
                                placementToken: "above")
                default:
                    return nil
                }
            }
        }
    }
}
