import Foundation
import MusicCore
import MusicXML

/// Interpret source direction declarations, not the merged tempo/controller
/// events that the performance plan uses.
enum WrittenPointDirectionProjection {
    typealias Mark = ScoreNotationProjection.Mark
    typealias Run = ScoreWrittenPointMark.Run
    typealias Element = MusicXMLWrittenElement

    private static let dynamicTokens = Set(
        "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init)
    )
    private static let inheritableStyle = Set(
        "font-family font-size font-style font-weight color justify halign valign underline overline line-through rotation letter-spacing line-height enclosure xml:lang dir xml:space".split(separator: " ").map(String.init)
    )

    private struct EndpointKey: Hashable {
        let source: ScoreDirectionLineEndpoint.SourceKey
        let tick: Int
    }

    static func marks(from events: [MusicXMLWrittenDirection],
                      directionLines: ScoreDirectionLinePairing,
                      displayStaff: (ScoreEventScope) -> Int?) -> [Mark] {
        var pedalLines: Set<EndpointKey> = []
        var octaveContinuations: [EndpointKey: OctaveContinuation] = [:]
        for span in directionLines.performedSpans {
            guard let start = span.endpoints.first, start.family == .octaveShift,
                  let direction = start.attributes["type"].flatMap(ScoreWrittenPointMark.OctaveDirection.init(rawValue:)),
                  let size = Int(start.attributes["size"] ?? "8"), [8, 15, 22].contains(size) else { continue }
            let continuation = OctaveContinuation(direction: direction, size: size,
                placement: start.placementToken ?? (direction == .up ? "below" : "above"))
            for endpoint in span.endpoints where endpoint.role == .continuation {
                octaveContinuations[.init(source: endpoint.sourceKey, tick: endpoint.tick)] = continuation
            }
        }
        for span in directionLines.performedSpans where span.endpoints.first?.family == .pedal {
            var drawsLine = false
            for endpoint in span.endpoints {
                drawsLine = endpoint.attributes["line"].map { $0 == "yes" } ?? drawsLine
                if drawsLine {
                    pedalLines.insert(.init(source: endpoint.sourceKey, tick: endpoint.tick))
                }
            }
        }
        var result: [Mark] = []
        for group in Dictionary(grouping: events, by: \.performedID).values {
            var inherited: [String: String] = [:]
            for event in group.sorted(by: { $0.sourceElementOrdinal < $1.sourceElementOrdinal }) {
                let element = event.element
                let attributes = inherited.merging(element.attributes) { _, current in current }
                for (key, value) in element.attributes where inheritableStyle.contains(key) {
                    inherited[key] = value
                }
                let key = EndpointKey(source: .init(direction: event.sourceID,
                    elementOrdinal: event.sourceElementOrdinal), tick: event.tick)
                let pedalLine = element.attributes["line"].map { $0 == "yes" } ?? pedalLines.contains(key)
                guard event.isPrintObjectVisible,
                      let content = content(element, pedalLine: pedalLine, octaveContinuation: octaveContinuations[key]) else { continue }
                var style = attributes
                if element.name == "rehearsal" && style["enclosure"] == nil {
                    style["enclosure"] = "square"
                }
                if element.name == "octave-shift" && style["halign"] == nil {
                    style["halign"] = "left"
                }
                let placement = event.placementToken ?? octaveContinuations[key]?.placement ?? (element.name == "octave-shift"
                    ? (element.attributes["type"] == "up" ? "below" : "above") : nil)
                result.append(.init(id: event.id, tick: event.tick,
                    staff: displayStaff(event.scope), voice: event.scope.voice,
                    kind: content.kind, text: content.text,
                    placementToken: placement,
                    writtenPoint: .init(owner: .direction(event.performedID),
                        sourceElementOrdinal: event.sourceElementOrdinal,
                        horizontalOriginTick: event.measureStartTick, attributes: style,
                        runs: content.runs, editorial: event.editorial)))
            }
        }
        return result.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if let a = $0.writtenPoint, let b = $1.writtenPoint,
               a.owner == b.owner {
                return a.sourceElementOrdinal < b.sourceElementOrdinal
            }
            return $0.id < $1.id
        }
    }

    private struct Content {
        let kind: Mark.Kind
        let text: String?
        let runs: [Run]
    }

    private struct OctaveContinuation {
        let direction: ScoreWrittenPointMark.OctaveDirection
        let size: Int
        let placement: String
    }

    private static func content(_ element: Element, pedalLine: Bool, octaveContinuation: OctaveContinuation?) -> Content? {
        let text = element.attributes["xml:space"] == "preserve" ? element.text :
            element.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element.name {
        case "words", "rehearsal", "other-direction":
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return .init(kind: element.name == "rehearsal" ? .rehearsal : .text,
                         text: text, runs: [.text(text)])
        case "dynamics":
            let runs: [Run] = element.children.compactMap { child in
                if dynamicTokens.contains(child.name) { return .dynamic(child.name) }
                let value = child.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return child.name == "other-dynamics" && !value.isEmpty ? .text(value) : nil
            }
            guard !runs.isEmpty else { return nil }
            let label = runs.compactMap { run -> String? in
                switch run {
                case let .dynamic(token), let .text(token, _): token
                default: nil
                }
            }.joined()
            return .init(kind: .dynamic, text: label, runs: runs)
        case "metronome":
            return metronome(element)
        case "segno", "coda":
            let name = element.attributes["smufl"] ?? element.name
            guard name.hasPrefix(element.name) else { return nil }
            return .init(kind: .symbol, text: name, runs: [.symbol(name)])
        case "symbol":
            guard !text.isEmpty else { return nil }
            return .init(kind: .symbol, text: text, runs: [.symbol(text)])
        case "octave-shift":
            let continues = element.attributes["type"] == "continue"
            // A continuation inherits the paired start's size and direction;
            // it is not a new transposition and cannot alter performed pitch.
            let direction = continues ? octaveContinuation?.direction :
                element.attributes["type"].flatMap(ScoreWrittenPointMark.OctaveDirection.init(rawValue:))
            let size = continues ? octaveContinuation?.size : Int(element.attributes["size"] ?? "8")
            guard let direction, let size else { return nil }
            let name: String? = switch (direction, size, continues) {
            case (_, 8, true): "ottava"
            case (_, 15, true): "quindicesima"
            case (_, 22, true): "ventiduesima"
            case (.down, 8, false): "ottavaAlta"
            case (.up, 8, false): "ottavaBassaVb"
            case (.down, 15, false): "quindicesimaAlta"
            case (.up, 15, false): "quindicesimaBassaMb"
            case (.down, 22, false): "ventiduesimaAlta"
            case (.up, 22, false): "ventiduesimaBassaMb"
            default: nil
            }
            guard let name else { return nil }
            return .init(kind: .symbol, text: name,
                runs: [.octaveShift(size: size, direction: direction, continuation: continues)])
        case "pedal":
            let sign = element.attributes["sign"].map { $0 == "yes" } ?? !pedalLine
            // The change notch belongs to the written line, not to a second
            // release/restart sign. Controller changes remain independent.
            guard sign, !(pedalLine && element.attributes["type"] == "change") else { return nil }
            let short = element.attributes["abbreviated"] == "yes"
            switch element.attributes["type"] {
            case "start":
                return .init(kind: .pedalStart, text: nil,
                             runs: [.symbol(short ? "keyboardPedalP" : "keyboardPedalPed")])
            case "sostenuto":
                return .init(kind: .pedalStart, text: nil,
                             runs: [.symbol(short ? "keyboardPedalS" : "keyboardPedalSost")])
            case "stop":
                return .init(kind: .pedalStop, text: nil, runs: [.symbol("keyboardPedalUp")])
            case "change":
                return .init(kind: .pedalChange, text: nil,
                             runs: [.symbol("keyboardPedalUp"), .text(" "), .symbol("keyboardPedalPed")])
            default: return nil
            }
        default: return nil
        }
    }

    private static func metronome(_ element: Element) -> Content? {
        // Regular beat-unit tempo and beat-unit metric modulation. More
        // elaborate metronome-note/tied structures retain their raw source.
        var beats: [(ScoreNoteType, Int)] = []
        var perMinute: String?
        for child in element.children {
            switch child.name {
            case "beat-unit":
                guard let type = ScoreNoteType(rawValue: child.text.trimmingCharacters(in: .whitespacesAndNewlines))
                else { return nil }
                beats.append((type, 0))
            case "beat-unit-dot":
                guard !beats.isEmpty else { return nil }
                beats[beats.count - 1].1 += 1
            case "per-minute":
                perMinute = child.text.trimmingCharacters(in: .whitespacesAndNewlines)
            default: return nil
            }
        }
        guard beats.count == 1 && perMinute?.isEmpty == false ||
                beats.count == 2 && perMinute == nil else { return nil }
        func label(_ beat: (ScoreNoteType, Int)) -> String {
            let token: String = switch beat.0 {
            case .whole: "𝅝"
            case .half: "𝅗𝅥"
            case .quarter: "♩"
            case .eighth: "♪"
            default: beat.0.rawValue
            }
            return token + String(repeating: ".", count: beat.1)
        }
        let parentheses = element.attributes["parentheses"] == "yes"
        var runs: [Run] = parentheses ? [.text("(")] : []
        runs += [.beat(beats[0].0, dots: beats[0].1), .text(" = ")]
        var text = label(beats[0]) + " = "
        if let perMinute {
            runs.append(.text(perMinute))
            text += perMinute
        } else {
            runs.append(.beat(beats[1].0, dots: beats[1].1))
            text += label(beats[1])
        }
        if parentheses { runs.append(.text(")")); text = "(" + text + ")" }
        return .init(kind: .tempo, text: text, runs: runs)
    }
}
