import MusicCore
import CoreGraphics
@testable import PianoNotation
import Testing

@Test
func writtenStemEndpointUsesGlobalStaffSpacesAndPreservesAttachment() throws {
    let service = GrandStaffChordLayoutService()
    for direction in [GrandStaffStemDirection.up, .down] {
        for spacing in [CGFloat(8), 14, 24] {
            let sign = direction == .up ? 1.0 : -1.0
            let x = CGFloat(60)
            let centerY = CGFloat(100)
            let topY = centerY - 2 * spacing
            func geometry(_ attributes: ScoreWrittenStyle) throws -> GrandStaffChordLayoutService.StemGeometry {
                let stem = GrandStaffNotationStem(direction: direction, isVisible: true,
                    startItemID: "note", endItemID: "note", xOffset: 0.5,
                    written: GrandStaffWrittenStem(attributes: attributes, staffNumber: 2, noteheadLeft: -0.6))
                return try #require(service.stemGeometry(stem: stem, chordX: x,
                    noteheadWidth: 1.18 * spacing, stemLength: 3.5 * spacing,
                    lineSpacing: spacing, staffTopY: { staff in staff == 2 ? topY : 0 },
                    noteCentersByID: ["note": CGPoint(x: x, y: centerY)]))
            }
            let automatic = try geometry(.init())
            let extended = try geometry(.init(position: .init(relativeX: 4, relativeY: 15)))
            let shortened = try geometry(.init(position: .init(relativeY: -15)))
            let reversed = try geometry(.init(position: .init(relativeY: -100)))
            #expect(extended.start == automatic.start)
            #expect(abs(extended.end.x - automatic.end.x - 0.4 * spacing) < 1e-8)
            #expect(abs(extended.end.y - automatic.end.y + sign * 1.5 * spacing) < 1e-8)
            #expect(abs(shortened.end.y - automatic.end.y - sign * 1.5 * spacing) < 1e-8)
            #expect(abs(reversed.end.y - automatic.end.y) < 1e-8)
            let absoluteY = direction == .up ? 3.0 : -7.0
            let absolute = try geometry(.init(position: .init(defaultX: 5, defaultY: absoluteY * 10, relativeX: 4, relativeY: 10)))
            #expect(absolute.start == automatic.start)
            #expect(abs(absolute.end.x - x - 0.3 * spacing) < 1e-8)
            #expect(abs(absolute.end.y - topY + (absoluteY + sign) * spacing) < 1e-8)
        }
    }
}

@Test
func writtenStemColorsPreserveOpacitySeparatelyFromGeometry() throws {
    let colors: [UInt32] = [0xFFFF0000, 0x800000FF, 0x000000FF]
    for expected in colors {
        let style = try #require(GrandStaffWrittenStem(attributes: .init(color: expected), staffNumber: 1, noteheadLeft: 0))
        #expect(style.argb == expected)
        #expect(style.position == nil)
        #expect(style.tipX(automatic: 2) == 2)
        #expect(style.tipY(automatic: 5, noteCenter: 1, staffTop: 4, direction: .up) == 5)
    }
    #expect(GrandStaffWrittenStem(attributes: .init(declaredFields: [.color]), staffNumber: 1, noteheadLeft: 0) == nil)
}
