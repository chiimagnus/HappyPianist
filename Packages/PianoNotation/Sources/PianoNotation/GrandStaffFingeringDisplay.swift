import MusicCore

/// Engraving convention: a substitution joins adjacent source fingers with a
/// dash, an alternate is parenthesized, and an unspecified partner is never
/// replaced by an invented finger number.
struct GrandStaffFingeringDisplay: Equatable {
    let fingerings: [ScoreWrittenFingering]
    let placement: ScorePlacement?

    var text: String {
        let joined = fingerings.map(\.fingering.text).joined(separator: "–")
        let value = fingerings.count == 1 && fingerings[0].fingering.substitution == .enabled
            ? "–" + joined : joined
        return fingerings[0].fingering.alternate == .enabled ? "(" + value + ")" : value
    }

    func writtenPoint(owner: ScoreNoteOccurrenceID, tick: Int, ordinal: Int,
                      editorialByOrdinal: [Int: ScoreEditorial] = [:]) -> ScoreWrittenPointMark {
        let attributes = fingerings.first?.appearance.style ?? .init()
        let placement = ScoreWrittenStyle(position: attributes.position,
            declaredFields: attributes.declaredFields.intersection([.defaultX, .defaultY, .relativeX, .relativeY]))
        let runs: [ScoreWrittenPointMark.Run] = fingerings.enumerated().map { index, written in
            let fingering = written.fingering
            var text = fingering.text
            if index > 0 || (fingerings.count == 1 && fingering.substitution == .enabled) { text = "–" + text }
            if fingerings[0].fingering.alternate == .enabled {
                if index == 0 { text = "(" + text }
                if index == fingerings.count - 1 { text += ")" }
            }
            let style = written.appearance.style
            return .text(text, style: .init(color: style.color, fontFamilies: style.fontFamilies,
                fontSize: style.fontSize, fontStyle: style.fontStyle, fontWeight: style.fontWeight,
                declaredFields: style.declaredFields.intersection([.color, .fontFamilies, .fontSize, .fontStyle, .fontWeight])))
        }
        return .init(owner: .note(owner), sourceElementOrdinal: ordinal,
            horizontalOriginTick: tick, style: placement, runs: runs,
            editorial: fingerings.first?.fingering.sourceID.flatMap { editorialByOrdinal[$0.sourceOrdinal] })
    }

    static func clusters(_ fingerings: [ScoreWrittenFingering],
                         editorialByOrdinal: [Int: ScoreEditorial] = [:]) -> [Self] {
        var groups: [[ScoreWrittenFingering]] = []
        for written in fingerings {
            let fingering = written.fingering
            guard !fingering.text.isEmpty else { continue }
            if let previous = groups.last?.last,
               previous.appearance.style.placement == written.appearance.style.placement,
               previous.fingering.sourceID.flatMap({ editorialByOrdinal[$0.sourceOrdinal] }) == fingering.sourceID.flatMap({ editorialByOrdinal[$0.sourceOrdinal] }),
               (previous.fingering.alternate == .enabled) == (fingering.alternate == .enabled),
               (fingering.substitution == .enabled || (previous.fingering.substitution == .enabled && groups.last?.count == 1)) {
                groups[groups.count - 1].append(written)
            } else {
                groups.append([written])
            }
        }
        return groups.map { Self(fingerings: $0, placement: $0.first?.appearance.resolvedPlacement) }
    }
}
