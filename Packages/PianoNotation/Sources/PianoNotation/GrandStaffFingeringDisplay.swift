import MusicCore

/// Engraving convention: a substitution joins adjacent source fingers with a
/// dash, an alternate is parenthesized, and an unspecified partner is never
/// replaced by an invented finger number.
struct GrandStaffFingeringDisplay: Equatable {
    let fingerings: [ScoreFingering]

    var text: String {
        let joined = fingerings.map(\.text).joined(separator: "–")
        let value = fingerings.count == 1 && fingerings[0].substitution == .enabled
            ? "–" + joined : joined
        return fingerings[0].alternate == .enabled ? "(" + value + ")" : value
    }

    var placementToken: String? { fingerings[0].placementToken }

    func writtenPoint(owner: ScoreNoteOccurrenceID, tick: Int, ordinal: Int,
                      appearances: [ScoreFingeringSourceID: ScoreFingeringAppearance],
                      editorialByOrdinal: [Int: ScoreEditorial] = [:]) -> ScoreWrittenPointMark {
        let attributes = fingerings.first?.sourceID.flatMap { appearances[$0]?.attributes } ?? [:]
        let placement = attributes.filter { ["default-x", "default-y", "relative-x", "relative-y"].contains($0.key) }
        let runs: [ScoreWrittenPointMark.Run] = fingerings.enumerated().map { index, fingering in
            var text = fingering.text
            if index > 0 || (fingerings.count == 1 && fingering.substitution == .enabled) { text = "–" + text }
            if fingerings[0].alternate == .enabled {
                if index == 0 { text = "(" + text }
                if index == fingerings.count - 1 { text += ")" }
            }
            let style = fingering.sourceID.flatMap { appearances[$0]?.attributes } ?? [:]
            return .text(text, attributes: style.filter {
                ["font-family", "font-size", "font-style", "font-weight", "color"].contains($0.key)
            })
        }
        return .init(owner: .note(owner), sourceElementOrdinal: ordinal,
            horizontalOriginTick: tick, attributes: placement, runs: runs,
            editorial: fingerings.first?.sourceID.flatMap { editorialByOrdinal[$0.sourceOrdinal] })
    }

    static func clusters(_ fingerings: [ScoreFingering], editorialByOrdinal: [Int: ScoreEditorial] = [:]) -> [Self] {
        var groups: [[ScoreFingering]] = []
        for fingering in fingerings {
            guard !fingering.text.isEmpty else { continue }
            if let previous = groups.last?.last,
               previous.placementToken == fingering.placementToken,
               previous.sourceID.flatMap({ editorialByOrdinal[$0.sourceOrdinal] }) == fingering.sourceID.flatMap({ editorialByOrdinal[$0.sourceOrdinal] }),
               (previous.alternate == .enabled) == (fingering.alternate == .enabled),
               (fingering.substitution == .enabled || (previous.substitution == .enabled && groups.last?.count == 1)) {
                groups[groups.count - 1].append(fingering)
            } else {
                groups.append([fingering])
            }
        }
        return groups.map { Self(fingerings: $0) }
    }
}
