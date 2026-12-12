import Foundation
import MusicCore
import SwiftUI

enum GrandStaffGlyphEnclosure: Equatable, Sendable {
    case noteheadParentheses
    case accidentalParentheses
    case accidentalBrackets

    static func editorial(_ editorial: ScoreEditorial?) -> [Self] {
        let attributes = editorial?.displayAttributes ?? [:]
        return (attributes["parentheses"] == "yes" ? [.accidentalParentheses] : [])
            + (attributes["bracket"] == "yes" ? [.accidentalBrackets] : [])
    }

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
    func editorialScale(_ editorial: ScoreEditorial?) -> Double {
        guard let size = ScoreNoteSize(writtenToken: editorial?.displayAttributes["size"] ?? "") else { return 1 }
        return noteSizeRatio(size)
    }

    /// Use the same canonical glyph bounds and actual outlines for all
    /// editorial enclosures. The result participates in layout and drawing.
    enum EditorialEnclosureSide { case left, right }

    func editorialEnclosurePath(bounds: CGRect, editorial: ScoreEditorial?,
                                side: EditorialEnclosureSide? = nil) -> Path {
        guard !bounds.isNull, !bounds.isEmpty else { return Path() }
        let enclosures = GrandStaffGlyphEnclosure.editorial(editorial)
        guard !enclosures.isEmpty else { return Path() }
        let glyph = enclosing(.init(minX: bounds.minX, minY: bounds.minY,
            maxX: bounds.maxX, maxY: bounds.maxY), with: enclosures)
        var path = Path()
        for (index, component) in glyph.components.enumerated() {
            if let side, (index.isMultiple(of: 2) ? EditorialEnclosureSide.left : .right) != side { continue }
            let ink = GrandStaffWrittenTextInk.measure(component.token.glyph, attributes: [:],
                musicFont: true, referenceEmStaffSpaces: 4)
            let offset = ink.advance / 2
            let transform = CGAffineTransform(a: component.scale, b: 0, c: 0, d: component.scale,
                tx: component.x - offset * component.scale, ty: component.y)
            path.addPath(Path(ink.path), transform: transform)
        }
        return path
    }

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
