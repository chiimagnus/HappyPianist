import CoreGraphics
import CoreText
import MusicCore
@testable import PianoNotation
import Testing

struct GrandStaffTextNoteheadInkTests {
    private let metrics = GrandStaffEngravingMetrics()

    @Test
    func orderedTextAndAccidentalPathsFitTheMeasuredHead() throws {
        let runs: [ScoreNoteheadTextRun] = [
            .init(kind: .displayText, text: "C", style: .init(fontWeight: .bold)),
            .init(kind: .accidentalText, text: "sharp", style: .init(color: 0xFFFF0000),
                writtenAccidental: .standard(.sharp)),
            .init(kind: .displayText, text: "4")
        ]
        for token: GrandStaffGlyphToken in [.noteheadBlack, .noteheadHalf, .noteheadDiamondBlack] {
            let ink = try #require(GrandStaffTextNoteheadInk.make(base: .glyph(token), source: runs,
                metrics: metrics, staffStep: 0, noteSize: .full))
            #expect(!ink.body.isEmpty)
            #expect(ink.runs.count == 3)
            #expect(ink.runs.map(\.argb) == [nil, 0xFFFF0000, nil])
            let a = ink.runs[0].path.cgPath.boundingBoxOfPath
            let b = ink.runs[1].path.cgPath.boundingBoxOfPath
            let c = ink.runs[2].path.cgPath.boundingBoxOfPath
            #expect(a.midX < b.midX && b.midX < c.midX)
            let body = ink.body.cgPath.boundingBoxOfPath
            #expect(ink.bounds.minX <= body.minX && ink.bounds.maxX >= body.maxX)
            for run in ink.runs {
                let bounds = run.path.cgPath.boundingBoxOfPath
                #expect(body.contains(bounds))
                #expect(bounds.width > 0 && bounds.height > 0)
            }
        }
    }

    @Test
    func nativeShapingRespectsTypographyAndExplicitWhitespace() {
        let plain = GrandStaffWrittenTextInk.measure("C4", attributes: .init())
        let tracked = GrandStaffWrittenTextInk.measure("C4", attributes: .init(letterSpacing: 0.5))
        let bold = GrandStaffWrittenTextInk.measure("C4", attributes: .init(fontWeight: .bold))
        let larger = GrandStaffWrittenTextInk.measure("C4", attributes: .init(fontSize: .points(18)))
        #expect(!plain.path.isEmpty)
        #expect(tracked.advance > plain.advance)
        #expect(bold.path != plain.path)
        #expect(larger.path.boundingBoxOfPath.height > plain.path.boundingBoxOfPath.height)
        let collapsed = GrandStaffWrittenTextInk.measure("C  4", attributes: .init())
        let preserved = GrandStaffWrittenTextInk.measure("C  4", attributes: .init(preservesWhitespace: true))
        #expect(preserved.advance > collapsed.advance)
        let malformed = GrandStaffWrittenTextInk.measure("C4", attributes: .init(declaredFields: [.rotation, .letterSpacing]))
        #expect(malformed == plain)
    }

    @Test
    func explicitLineBreaksAndJustificationUseMeasuredLines() {
        let single = GrandStaffWrittenTextInk.measure("WW I", attributes: .init())
        let left = GrandStaffWrittenTextInk.measure("WW\nI", attributes: .init(justification: .left))
        let center = GrandStaffWrittenTextInk.measure("WW\nI", attributes: .init(justification: .center))
        let right = GrandStaffWrittenTextInk.measure("WW\nI", attributes: .init(justification: .right))
        #expect(left.path.boundingBoxOfPath.height > single.path.boundingBoxOfPath.height * 1.5)
        #expect(left.advance == center.advance && center.advance == right.advance)
        #expect(left.path != center.path && center.path != right.path && left.path != right.path)
        let tight = GrandStaffWrittenTextInk.measure("WW\nI", attributes: .init(lineHeight: 80))
        let loose = GrandStaffWrittenTextInk.measure("WW\nI", attributes: .init(lineHeight: 180))
        #expect(loose.path.boundingBoxOfPath.height > tight.path.boundingBoxOfPath.height)
    }

    @Test
    func rotationUsesTheWrittenAlignmentPoint() {
        func ink(_ horizontal: ScoreHorizontalAlignment, _ vertical: ScoreVerticalAlignment) -> GrandStaffWrittenTextInk {
            GrandStaffWrittenTextInk.measure("C4", attributes: .init(horizontalAlignment: horizontal, verticalAlignment: vertical, rotation: 90))
        }
        let left = ink(.left, .baseline).path.boundingBoxOfPath
        let center = ink(.center, .baseline).path.boundingBoxOfPath
        let right = ink(.right, .baseline).path.boundingBoxOfPath
        #expect(left.midY < center.midY && center.midY < right.midY)
        let top = ink(.left, .top).path.boundingBoxOfPath
        let bottom = ink(.left, .bottom).path.boundingBoxOfPath
        #expect(top.midX < bottom.midX)
        let unrotated = GrandStaffWrittenTextInk.measure("C4", attributes: .init()).path.boundingBoxOfPath
        #expect(abs(left.width - unrotated.height) < 0.001)
        #expect(abs(left.height - unrotated.width) < 0.001)
    }

    @Test
    func explicitFontSizesSurviveHeadFittingRatherThanBeingNormalizedAway() throws {
        let sizes: [(ScoreFontSize, Double)] = [(.points(4.5), 0.5), (.points(9), 1), (.points(18), 2),
            (.relative(.xxSmall), 0.6), (.relative(.xSmall), 0.75), (.relative(.small), 0.85), (.relative(.medium), 1),
            (.relative(.large), 1.2), (.relative(.xLarge), 1.44), (.relative(.xxLarge), 1.73)]
        for noteSize in ScoreNoteSize.allCases {
            func ink(_ fontSize: ScoreFontSize?) throws -> GrandStaffTextNoteheadInk {
                let attributes = ScoreWrittenStyle(fontFamilies: ["Bravura"], fontSize: fontSize)
                return try #require(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack),
                    source: [.init(kind: .displayText, text: GrandStaffGlyphToken.accidentalSharp.glyph, style: attributes)],
                    metrics: metrics, staffStep: 0, noteSize: noteSize))
            }
            let automatic = try ink(nil)
            let normal = automatic.runs[0].path.cgPath.boundingBoxOfPath
            for (token, ratio) in sizes {
                let written = try ink(token)
                let actual = written.runs[0].path.cgPath.boundingBoxOfPath
                #expect(abs(actual.height / normal.height - ratio) < 0.005, "\(token) / \(noteSize)")
                #expect(abs(actual.width / normal.width - ratio) < 0.005, "\(token) / \(noteSize)")
                #expect(written.bounds.minY <= actual.minY && written.bounds.maxY >= actual.maxY)
            }
            #expect(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack),
                source: [.init(kind: .displayText, text: GrandStaffGlyphToken.accidentalSharp.glyph,
                    style: .init(fontFamilies: ["Bravura"], fontSize: .points(0)))],
                metrics: metrics, staffStep: 0, noteSize: noteSize) == nil)
            for token: ScoreFontSize? in [.points(-3), .points(.nan), .points(.infinity), nil] {
                #expect(try ink(token) == automatic, "\(token)")
            }
        }
    }

    @Test
    func everyWrittenTextEnclosureProducesMeasuredOutline() {
        let plain = GrandStaffWrittenTextInk.measure("C4", attributes: .init())
        let shapes: [ScoreTextEnclosure] = [.rectangle, .square, .oval, .circle, .bracket, .invertedBracket, .triangle, .diamond,
            .pentagon, .hexagon, .heptagon, .octagon, .nonagon, .decagon]
        let paths = shapes.map { GrandStaffWrittenTextInk.measure("C4", attributes: .init(enclosure: $0)).path }
        let original = plain.path.boundingBoxOfPath
        for (shape, path) in zip(shapes, paths) {
            #expect(path != plain.path, "\(shape)")
            let bounds = path.boundingBoxOfPath
            #expect(bounds.contains(original), "\(shape)")
            #expect(bounds.width > original.width && bounds.height > original.height, "\(shape)")
        }
        for i in paths.indices {
            for j in paths.indices where j > i {
                #expect(paths[i] != paths[j], "\(shapes[i]) / \(shapes[j])")
            }
        }
        #expect(GrandStaffWrittenTextInk.measure("C4", attributes: .init(enclosure: ScoreTextEnclosure.none)) == plain)
    }

    @Test
    func explicitNamedAccidentalsUseTheirOwnInkRatherThanStandardSubstitutes() throws {
        func ink(_ accidental: ScoreAccidentalKind, name: String? = nil) -> GrandStaffTextNoteheadInk? {
            GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [
                .init(kind: .accidentalText, text: accidental.rawValue,
                    writtenAccidental: .init(kind: accidental, smuflName: name))
            ], metrics: metrics, staffStep: 0, noteSize: .full)
        }
        let standard = try #require(ink(.sharp))
        #expect(ink(.unsupported, name: "accidentalSharp") == standard)
        let names = ["accSagittal5CommaUp", "accidentalSharpOneArrowUp", "medRenFlatHardB", "kievanAccidentalFlat"]
        for name in names {
            let named = try #require(ink(.unsupported, name: name), "\(name)")
            #expect(named.runs.count == 1 && named.runs.first?.path.isEmpty == false)
            #expect(named != standard)
            #expect(ink(.sharp, name: name) == named)
        }
        for name in ["accidentalNotARealGlyph", "accSagittalUnused1", "noteheadBlack"] {
            #expect(ink(.sharp, name: name) == nil, "\(name)")
        }
    }

    @Test
    func everyCanonicalNamedAccidentalUsesTheExactBundledFontOutline() throws {
        try PianoNotationFont.register()
        #expect(ScoreNamedAccidentalGlyph.allCases.count == 491)
        for glyph in ScoreNamedAccidentalGlyph.allCases {
            let scalar = try #require(UnicodeScalar(glyph.codePoint))
            let expected = try #require(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [
                .init(kind: .displayText, text: String(scalar), style: .init(fontFamilies: ["Bravura"]))
            ], metrics: metrics, staffStep: 0, noteSize: .full), "\(glyph.name)")
            let actual = try #require(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [
                .init(kind: .accidentalText, text: "other", writtenAccidental: .named(glyph))
            ], metrics: metrics, staffStep: 0, noteSize: .full), "\(glyph.name)")
            #expect(!actual.runs[0].path.isEmpty, "\(glyph.name)")
            #expect(actual == expected, "\(glyph.name)")
            if let token = GrandStaffGlyphToken(rawValue: glyph.name) {
                #expect(token.smuflCodePoint == glyph.codePoint, "\(glyph.name)")
            }
        }
    }

    @Test
    func writtenOffsetsSurviveAutomaticHeadFittingAtEveryNoteSize() throws {
        for size: ScoreNoteSize in [.full, .cue, .graceCue, .large] {
            func make(_ attributes: ScoreWrittenStyle) throws -> GrandStaffTextNoteheadInk {
                try #require(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [
                    .init(kind: .displayText, text: "C4", style: attributes)
                ], metrics: metrics, staffStep: 4, noteSize: size))
            }
            let automatic = try make(.init())
            let moved = try make(.init(position: .init(relativeX: 12.5, relativeY: -7.5)))
            let a = automatic.runs[0].path.cgPath.boundingBoxOfPath
            let b = moved.runs[0].path.cgPath.boundingBoxOfPath
            let scale = metrics.glyphScale(size: size)
            #expect(abs((b.midX - a.midX) * scale - 1.25) < 0.0001)
            #expect(abs((b.midY - a.midY) * scale + 0.75) < 0.0001)
            #expect(abs(a.width - b.width) < 0.0001 && abs(a.height - b.height) < 0.0001)
            #expect(moved.body == automatic.body)
            #expect(moved.bounds.maxX >= b.maxX && moved.bounds.minY <= b.minY)
            #expect(try make(.init(declaredFields: [.relativeX, .relativeY])) == automatic)
        }
    }

    @Test
    func explicitAlignmentUsesNoteLeftAndStaffTopOrigins() throws {
        for size: ScoreNoteSize in [.full, .cue, .graceCue, .large] {
            let scale = metrics.glyphScale(size: size)
            for step in [-2, 4, 10] {
                for horizontal: ScoreHorizontalAlignment in [.left, .center, .right] {
                    for vertical: ScoreVerticalAlignment in [.top, .middle, .bottom] {
                        let ink = try #require(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadHalf), source: [
                            .init(kind: .displayText, text: "C4", style: .init(position: .init(defaultX: 7.5, defaultY: -17.5, relativeX: 2.5, relativeY: -2.5), horizontalAlignment: horizontal, verticalAlignment: vertical))
                        ], metrics: metrics, staffStep: step, noteSize: size))
                        let body = ink.body.cgPath.boundingBoxOfPath
                        let bounds = ink.runs[0].path.cgPath.boundingBoxOfPath
                        let x = horizontal == .left ? bounds.minX : horizontal == .right ? bounds.maxX : bounds.midX
                        let y = vertical == .top ? bounds.maxY : vertical == .bottom ? bounds.minY : bounds.midY
                        #expect(abs((x - body.minX) * scale - 1) < 0.0001)
                        #expect(abs(y * scale - (Double(8 - step) / 2 - 2)) < 0.0001)
                        #expect(ink.bounds.minX <= bounds.minX && ink.bounds.maxX >= bounds.maxX)
                        #expect(ink.bounds.minY <= bounds.minY && ink.bounds.maxY >= bounds.maxY)
                    }
                }
            }
        }
    }

    @Test
    func emptyAndUnsupportedRunsDoNotReplaceTheHead() {
        #expect(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [],
            metrics: metrics, staffStep: 0, noteSize: .full) == nil)
        #expect(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack),
            source: [.init(kind: .accidentalText, text: "invalid")],
            metrics: metrics, staffStep: 0, noteSize: .full) == nil)
    }

    @Test
    func assembledTextBodiesPreserveTheUnionOfOverlappingCanonicalPieces() throws {
        try PianoNotationFont.register()
        let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 4, nil)
        for bottom in ScoreNamedClusterGlyph.allCases where bottom.rawValue.hasSuffix("Bottom") {
            let span = GrandStaffNoteheadInk.ClusterSpan(ownerID: "owner", minimumStaffStep: 0, maximumStaffStep: 5)
            let assembly = try #require(bottom.assembly(span: span, staffStep: 0, noteSize: .full, metrics: metrics))
            let ink = try #require(GrandStaffTextNoteheadInk.make(base: .namedCluster(bottom, span: span),
                members: [.init(staffStep: 0, source: []), .init(staffStep: 1, source: [.init(kind: .displayText, text: "I")]),
                    .init(staffStep: 5, source: [])], metrics: metrics, staffStep: 0, noteSize: .full))
            let pieces = try assembly.components.map { component -> CGPath in
                let chars = Array(component.token.glyph.utf16)
                var glyph = CGGlyph()
                #expect(CTFontGetGlyphsForCharacters(font, chars, &glyph, 1))
                let outline = try #require(CTFontCreatePathForGlyph(font, glyph, nil))
                var advance = CGSize.zero
                CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
                var transform = CGAffineTransform(translationX: component.x, y: component.y)
                    .scaledBy(x: component.scale, y: component.scale).translatedBy(x: -advance.width / 2, y: 0)
                return try #require(outline.copy(using: &transform))
            }
            let body = ink.body.cgPath
            let bounds = body.boundingBoxOfPath
            #expect(abs(bounds.width - assembly.bounds.width) < 0.01)
            var overlapSamples = 0
            for x in stride(from: bounds.minX + 0.021, to: bounds.maxX, by: 0.043) {
                for y in stride(from: bounds.minY + 0.017, to: bounds.maxY, by: 0.037) {
                    let point = CGPoint(x: x, y: y)
                    let coverage = pieces.filter { $0.contains(point, using: .evenOdd) }.count
                    if coverage > 1 {
                        overlapSamples += 1
                        #expect(body.contains(point, using: .evenOdd), Comment(rawValue: bottom.rawValue))
                    }
                }
            }
            #expect(overlapSamples > 0, Comment(rawValue: bottom.rawValue))
        }
    }

}
