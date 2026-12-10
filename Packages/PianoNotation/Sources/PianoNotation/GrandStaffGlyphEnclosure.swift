import Foundation

enum GrandStaffGlyphEnclosure: Equatable, Sendable {
    case noteheadParentheses
    case accidentalParentheses
    case accidentalBrackets

    var pair: (GrandStaffGlyphToken, GrandStaffGlyphToken) {
        switch self {
        case .noteheadParentheses: (.noteheadParenthesisLeft, .noteheadParenthesisRight)
        case .accidentalParentheses: (.accidentalParensLeft, .accidentalParensRight)
        case .accidentalBrackets: (.accidentalBracketLeft, .accidentalBracketRight)
        }
    }
}

struct GrandStaffEnclosedGlyph: Equatable, Sendable {
    struct Component: Equatable, Sendable {
        let token: GrandStaffGlyphToken
        let x: Double
        let y: Double
        let scale: Double
    }

    let bounds: GrandStaffGlyphBounds
    let components: [Component]
}

extension GrandStaffEngravingMetrics {
    func bounds(for token: GrandStaffGlyphToken, enclosures: [GrandStaffGlyphEnclosure]) -> GrandStaffGlyphBounds? {
        enclosures.isEmpty ? bounds(for: token) : enclosedGlyph(token, enclosures: enclosures)?.bounds
    }

    func enclosedGlyph(
        _ token: GrandStaffGlyphToken,
        enclosures: [GrandStaffGlyphEnclosure]
    ) -> GrandStaffEnclosedGlyph? {
        guard let base = bounds(for: token) else { return nil }
        let enclosed = enclosing(base, with: enclosures)
        return GrandStaffEnclosedGlyph(bounds: enclosed.bounds,
            components: [.init(token: token, x: 0, y: 0, scale: 1)] + enclosed.components)
    }

    /// Surround any measured body; the caller supplies its own base ink.
    func enclosing(
        _ base: GrandStaffGlyphBounds, with enclosures: [GrandStaffGlyphEnclosure]
    ) -> GrandStaffEnclosedGlyph {
        var extent = base
        var components: [GrandStaffEnclosedGlyph.Component] = []
        for enclosure in enclosures {
            let (left, right) = enclosure.pair
            guard let leftBounds = bounds(for: left), let rightBounds = bounds(for: right) else { continue }
            let scale = max(1, extent.height / min(leftBounds.height, rightBounds.height))
            let centerY = (extent.minY + extent.maxY) / 2
            let leftX = extent.minX - 0.10 - leftBounds.maxX * scale
            let rightX = extent.maxX + 0.10 - rightBounds.minX * scale
            let leftY = centerY - (leftBounds.minY + leftBounds.maxY) / 2 * scale
            let rightY = centerY - (rightBounds.minY + rightBounds.maxY) / 2 * scale
            components.append(.init(token: left, x: leftX, y: leftY, scale: scale))
            components.append(.init(token: right, x: rightX, y: rightY, scale: scale))
            extent = .init(
                minX: leftX + leftBounds.minX * scale,
                minY: min(extent.minY, leftY + leftBounds.minY * scale, rightY + rightBounds.minY * scale),
                maxX: rightX + rightBounds.maxX * scale,
                maxY: max(extent.maxY, leftY + leftBounds.maxY * scale, rightY + rightBounds.maxY * scale)
            )
        }
        return GrandStaffEnclosedGlyph(bounds: extent, components: components)
    }
}
