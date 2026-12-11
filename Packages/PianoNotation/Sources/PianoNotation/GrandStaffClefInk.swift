import SwiftUI

/// Baseline-relative clef ink in staff spaces, shared by layout and Canvas.
struct GrandStaffClefInk: Equatable, Sendable {
    let path: Path
    let advance: Double
    var bounds: CGRect { path.isEmpty ? .zero : path.boundingRect }

    private struct Key: Hashable, Sendable {
        let glyph: String
        let number: String?
        let above: Bool
    }

    private static let catalog: [Key: Self] = {
        var result: [Key: Self] = [:]
        for sign in ["G", "F", "C"] {
            for shift in -9...9 {
                guard let token = GrandStaffClefPlacement.glyphToken(signToken: sign, octaveChange: shift) else { continue }
                let key = key(glyph: token.glyph, signToken: sign, octaveChange: shift)
                if result[key] == nil { result[key] = measure(key) }
            }
        }
        return result
    }()

    static func make(glyph: String, signToken: String?, octaveChange: Int?) -> Self {
        guard !glyph.isEmpty else { return .init(path: Path(), advance: 0) }
        let key = key(glyph: glyph, signToken: signToken, octaveChange: octaveChange)
        return catalog[key] ?? measure(key)
    }

    private static func key(glyph: String, signToken: String?, octaveChange: Int?) -> Key {
        let number = GrandStaffClefPlacement.supplementalOctaveNumber(signToken: signToken, octaveChange: octaveChange)
        return Key(glyph: glyph, number: number, above: number != nil && (octaveChange ?? 0) > 0)
    }

    private static func measure(_ key: Key) -> Self {
        let base = GrandStaffWrittenTextInk.measure(key.glyph, attributes: [:], musicFont: true,
            referenceEmStaffSpaces: 4)
        var path = Path(base.path)
        if let number = key.number {
            let numeral = GrandStaffWrittenTextInk.measure(number, attributes: ["font-family": "TimesNewRomanPSMT"],
                referenceEmStaffSpaces: 1.05)
            let baseBounds = path.boundingRect
            let numberBounds = numeral.path.boundingBoxOfPath
            let x = baseBounds.midX - numberBounds.midX
            let y = key.above ? baseBounds.maxY + 0.18 - numberBounds.minY
                : baseBounds.minY - 0.18 - numberBounds.maxY
            path.addPath(Path(numeral.path), transform: .init(translationX: x, y: y))
        }
        return .init(path: path, advance: path.isEmpty ? base.advance : max(base.advance, path.boundingRect.maxX))
    }

    func staffSteps(anchor: Int, scale: Double) -> [Int] {
        [Int(floor(Double(anchor) + 2 * scale * bounds.minY)),
         Int(ceil(Double(anchor) + 2 * scale * bounds.maxY))]
    }
}
