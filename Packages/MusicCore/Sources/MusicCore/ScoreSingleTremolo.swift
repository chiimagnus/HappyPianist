import Foundation

/// SMuFL Tremolos range names accepted by MusicXML for an unmeasured tremolo.
public enum ScoreTremoloGlyph: String, CaseIterable, Hashable, Sendable {
    case tremolo1
    case tremolo2
    case tremolo3
    case tremolo4
    case tremolo5
    case tremoloFingered1
    case tremoloFingered2
    case tremoloFingered3
    case tremoloFingered4
    case tremoloFingered5
    case buzzRoll
    case pendereckiTremolo
    case unmeasuredTremolo
    case unmeasuredTremoloSimple
    case tremoloDivisiDots2
    case tremoloDivisiDots3
    case tremoloDivisiDots4
    case tremoloDivisiDots6
    case stockhausenTremolo
    case oneHandedRollStevens
    case doubleLateralRollStevens
}

/// Written appearance, never a request to generate or alter performed events.
public enum ScoreSingleTremolo: Equatable, Hashable, Sendable {
    case measured(strokes: Int)
    case unmeasured(glyph: ScoreTremoloGlyph)
}

extension ScorePerformanceNotation {
    var writtenTremoloStrokeCount: Int? {
        guard kind == .tremolo,
              let marks = Int(textToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
              (0...8).contains(marks) else { return nil }
        return marks
    }

    public var isDoubleTremoloEndpoint: Bool {
        kind == .tremolo && (typeToken == "start" || typeToken == "stop")
    }

    public var writtenSingleTremolo: ScoreSingleTremolo? {
        guard let marks = writtenTremoloStrokeCount else { return nil }
        switch typeToken ?? "single" {
        case "single":
            return .measured(strokes: marks)
        case "unmeasured" where marks == 0:
            guard let glyph = ScoreTremoloGlyph(rawValue: attributes["smufl"] ?? "buzzRoll") else { return nil }
            return .unmeasured(glyph: glyph)
        default:
            // Double-note tremolos require paired written endpoints.
            return nil
        }
    }
}
