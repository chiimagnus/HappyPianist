import MusicCore

/// Traditional key signature runs share the same ordering and horizontal
/// advance between preparation and rendering. A cancellation before a barline
/// has a different coordinate origin from the new key.
struct GrandStaffKeyLayout: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        let fifths: Int
        let cancellation: Bool
        let x: Double

        static let stride = 0.78

        var width: Double { Self.width(fifths: fifths) }

        static func width(fifths: Int) -> Double {
            Double(abs(min(7, max(-7, fifths)))) * stride
        }
    }

    let inline: [Run]
    let beforeBarline: Run?
    let advance: Double

    var inlineWidth: Double { inline.reduce(0) { $0 + $1.width } }

    static func make(
        signature: ScoreKeySignature?, previous: ScoreKeySignature?,
        cancellation: ScoreKeyCancellation?, origin: Double,
        barlineExtent: Double?
    ) -> Self {
        guard let signature, signature.isPrintObjectVisible else {
            return .init(inline: [], beforeBarline: nil, advance: 0)
        }
        let fifths = signature.fifths
        // In the absence of a written instruction, retain the engine's
        // automatic cancellation convention on a change of traditional key.
        let cancelled = cancellation?.fifths ?? (previous?.fifths != fifths ? previous?.fifths ?? 0 : 0)
        let location = cancellation?.locationToken
        let precedesBarline = location == "before-barline" && barlineExtent != nil
        var beforeBarline: Run?
        var inline: [Run] = []
        var x = origin

        func append(_ value: Int, cancellation: Bool) {
            guard value != 0 else { return }
            let run = Run(fifths: value, cancellation: cancellation, x: x)
            inline.append(run)
            x += run.width + (cancellation ? 0.3 : 0)
        }

        if precedesBarline, cancelled != 0, let barlineExtent {
            beforeBarline = .init(fifths: cancelled, cancellation: true,
                x: -barlineExtent - Run.width(fifths: cancelled) - 0.3)
        } else if location != "right" {
            append(cancelled, cancellation: true)
        }
        append(fifths, cancellation: false)
        if location == "right", cancelled != 0 {
            if fifths != 0 { x += 0.3 }
            append(cancelled, cancellation: true)
            x -= 0.3
        }
        if !inline.isEmpty { x += 0.4 }
        return .init(inline: inline, beforeBarline: beforeBarline, advance: x - origin)
    }
}
