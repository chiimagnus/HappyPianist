import Foundation

extension MusicXMLScore {
    public var performanceNotationCountsByKind: [String: Int] {
        notes
            .flatMap(\.performanceNotations)
            .reduce(into: [String: Int]()) { counts, notation in
                counts[notation.diagnosticKindToken, default: 0] += 1
            }
    }

    public var unsupportedPerformanceNotationCountsByKind: [String: Int] {
        notes
            .flatMap(\.performanceNotations)
            .filter { $0.kind == .other }
            .reduce(into: [String: Int]()) { counts, notation in
                counts[notation.rawElementToken, default: 0] += 1
            }
    }
}
