import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

enum AlignmentPresenceFixture: String, CaseIterable, Sendable {
    case absent, reset, typedValue, declaredValue, inherited, localReset, localValue

    var style: ScoreWrittenStyle {
        let parent = ScoreWrittenStyle(justification: .right, horizontalAlignment: .right)
        switch self {
        case .absent: return .init(justification: .right)
        case .reset: return .init(justification: .right, declaredFields: [.horizontalAlignment])
        case .typedValue: return .init(justification: .right, horizontalAlignment: .left)
        case .declaredValue:
            return .init(justification: .right, horizontalAlignment: .center, declaredFields: [.horizontalAlignment])
        case .inherited: return parent.merging(.init())
        case .localReset: return parent.merging(.init(declaredFields: [.horizontalAlignment]))
        case .localValue: return parent.merging(.init(horizontalAlignment: .left))
        }
    }

    var textAlignment: ScoreHorizontalAlignment {
        switch self {
        case .absent, .inherited: .right
        case .typedValue, .localValue: .left
        case .reset, .localReset, .declaredValue: .center
        }
    }

    var pointAlignment: ScoreHorizontalAlignment {
        switch self {
        case .absent, .inherited: .right
        case .typedValue, .localValue, .reset, .localReset: .left
        case .declaredValue: .center
        }
    }
}

@Suite
struct GrandStaffAlignmentPresenceTests {
    @Test(arguments: AlignmentPresenceFixture.allCases)
    func writtenTextUsesDeclaredAlignmentPresenceForItsActualAnchor(_ fixture: AlignmentPresenceFixture) {
        let text = "Long line\nshort"
        let actual = GrandStaffWrittenTextInk.measure(text, attributes: fixture.style)
        let controlStyle = ScoreWrittenStyle(justification: .right, horizontalAlignment: fixture.textAlignment)
        let control = GrandStaffWrittenTextInk.measure(text, attributes: controlStyle)
        #expect(!actual.path.isEmpty)
        #expect(actual.path == control.path)
        #expect(actual.advance == control.advance)
        #expect(actual.alignmentPoint == control.alignmentPoint)
        let bounds = actual.path.boundingBoxOfPath
        switch fixture.textAlignment {
        case .left: #expect(actual.alignmentPoint.x == bounds.minX)
        case .center: #expect(actual.alignmentPoint.x == bounds.midX)
        case .right: #expect(actual.alignmentPoint.x == bounds.maxX)
        }
        var rotatedStyle = fixture.style
        rotatedStyle.rotation = 27
        var rotatedControl = controlStyle
        rotatedControl.rotation = 27
        #expect(GrandStaffWrittenTextInk.measure(text, attributes: rotatedStyle)
            == GrandStaffWrittenTextInk.measure(text, attributes: rotatedControl))
        if fixture == .typedValue {
            // A nonnil public typed value is effective without an explicit field-set argument.
            #expect(fixture.style.horizontalAlignment == .left)
            #expect(fixture.style.declaredFields.contains(.horizontalAlignment))
        }
    }

    @Test(arguments: [ScoreDirectionLineEndpoint.Family.pedal, .octaveShift, .dashes])
    func directionLineUsesDeclaredPlacementPresenceForItsActualGeometry(
        _ family: ScoreDirectionLineEndpoint.Family
    ) throws {
        let defaultBelow = family == .pedal || family == .octaveShift
        let parent = ScoreWrittenStyle(placement: .below)
        let cases: [(ScoreWrittenStyle, Bool)] = [
            (.init(), defaultBelow),
            (.init(declaredFields: [.placement]), false),
            (.init(placement: .above), false),
            (.init(placement: .below), true),
            (parent.merging(.init()), true),
            (parent.merging(.init(declaredFields: [.placement])), false),
            (parent.merging(.init(placement: .above)), false)
        ]
        func segment(_ style: ScoreWrittenStyle) throws -> GrandStaffDirectionLineSegment {
            let endpoints: [ScoreDirectionLineEndpoint] = [0, 100].enumerated().map { ordinal, tick in
                .init(occurrenceID: .init(sourceID: .init(partID: "P1", sourceMeasureIndex: 0,
                    sourceMeasureNumberToken: "1", sourceOrdinal: ordinal), occurrenceIndex: 0),
                    elementOrdinal: 0, family: family, role: ordinal == 0 ? .start : .stop,
                    tick: tick, measureStartTick: 0, scope: .init(partID: "P1", staff: 1, voice: 1),
                    displayStaff: 1, appearance: .init(style: style),
                    pedalAction: family == .pedal ? (ordinal == 0 ? .start : .stop) : nil,
                    octaveDirection: family == .octaveShift ? .up : nil, printsLine: true)
            }
            let spacing = GrandStaffHorizontalSpacingService.Layout(
                rhythmicPositionsByTick: [0: 0, 100: 10], barlinePositionsByTick: [0: 0, 100: 10],
                attributePositionsByTick: [:],
                rhythmicAnchors: [.init(tick: 0, position: 0), .init(tick: 100, position: 10)])
            let segments = GrandStaffDirectionLineLayout.prepare(
                pairing: .init(performedSpans: [.init(endpoints: endpoints)]), marks: [], spacing: spacing)
            #expect(segments.count == 1)
            return try #require(segments.first)
        }
        for (style, below) in cases {
            let actual = try segment(style)
            let control = try segment(.init(placement: below ? .below : .above))
            let body = try #require(actual.body)
            #expect(body.start.x == 0 && body.end.x == 10)
            #expect(body.start.y == (below ? 6.2 : -4.2))
            #expect(body.end.y == (below ? 6.2 : -4.2))
            #expect(actual.body == control.body)
            #expect(actual.decorations == control.decorations)
            #expect(actual.appearance == control.appearance)
        }
    }

    @Test(arguments: AlignmentPresenceFixture.allCases)
    func pointTextUsesDeclaredAlignmentPresenceForItsActualPath(_ fixture: AlignmentPresenceFixture) throws {
        func ink(_ style: ScoreWrittenStyle) throws -> GrandStaffPointInk {
            let source = ScoreWrittenPointMark(
                owner: .direction(.init(sourceID: .init(partID: "P1", sourceMeasureIndex: 0,
                    sourceMeasureNumberToken: "1", sourceOrdinal: 0), occurrenceIndex: 0)),
                sourceElementOrdinal: 0, horizontalOriginTick: 0, style: style,
                runs: [.text("Long line\nshort")])
            return try #require(GrandStaffPointInk.make(source: source, kind: .text))
        }
        let actual = try ink(fixture.style)
        let control = try ink(.init(justification: .right, horizontalAlignment: fixture.pointAlignment))
        #expect(!actual.path.isEmpty)
        #expect(actual.path == control.path)
        #expect(actual.bounds == control.bounds)
        #expect(actual.coloredRuns == control.coloredRuns)
        switch fixture.pointAlignment {
        case .left: #expect(abs(actual.bounds.minX) < 1e-8)
        case .center: #expect(abs((actual.bounds.minX + actual.bounds.maxX) / 2) < 1e-8)
        case .right: #expect(abs(actual.bounds.maxX) < 1e-8)
        }
    }
}
