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

    static func clusters(_ fingerings: [ScoreFingering]) -> [Self] {
        var groups: [[ScoreFingering]] = []
        for fingering in fingerings {
            guard !fingering.text.isEmpty else { continue }
            if let previous = groups.last?.last,
               previous.placementToken == fingering.placementToken,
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
