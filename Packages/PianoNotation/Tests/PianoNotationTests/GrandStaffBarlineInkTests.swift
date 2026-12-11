import MusicCore
@testable import PianoNotation
import Testing

@Test
func barlineStylesShareStrokeGeometryAndSpacing() {
    let styles = ScoreWrittenBarline.Style.allCases
    #expect(styles.count == 11)
    for style in styles {
        let ink = GrandStaffBarlineInk(style: style)
        let count: Int = switch style {
        case .none: 0
        case .lightLight, .lightHeavy, .heavyLight, .heavyHeavy: 2
        default: 1
        }
        #expect(ink.strokes.count == count)
        if let left = ink.strokes.first, let right = ink.strokes.last {
            let minimum = left.offset - left.width / 2
            let maximum = right.offset + right.width / 2
            #expect(abs(minimum + maximum) < 0.000001)
            #expect(abs(ink.horizontalExtent - maximum) < 0.000001)
            if count == 2 {
                #expect(abs((right.offset - right.width / 2) -
                    (left.offset + left.width / 2) - 0.4) < 0.000001)
            }
        } else {
            #expect(ink.horizontalExtent == 0)
        }
    }
    let final = GrandStaffBarlineInk(style: .lightHeavy).strokes
    let initial = GrandStaffBarlineInk(style: .heavyLight).strokes
    #expect(final[0].width < final[1].width)
    #expect(initial[0].width > initial[1].width)
    #expect(GrandStaffBarlineInk(style: .dotted).strokes.first?.type == .dotted)
    #expect(GrandStaffBarlineInk(style: .dashed).strokes.first?.type == .dashed)
    #expect(GrandStaffBarlineInk(style: .tick).strokes.first?.range == .tick)
    #expect(GrandStaffBarlineInk(style: .short).strokes.first?.range == .short)
}

@Test
func writtenBoundariesMergeOnlyMatchingStaffInkAndJoinOpposingRepeats() throws {
    let source = ScoreMeasureOccurrenceID(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 1), occurrenceIndex: 0)
    func bar(_ style: String?, staff: Int? = nil, color: String? = nil,
             direction: ScoreWrittenBarline.RepeatDirection? = nil) -> ScoreWrittenBarline {
        .init(measureOccurrenceID: source, sourceOrdinal: 0, tick: 100,
              staff: staff, locationToken: "right", styleToken: style,
              colorToken: color, repeatDirection: direction)
    }

    let hiddenUpper = GrandStaffBarlineLayout.prepare(implicitTicks: [100],
        written: [bar("none", staff: 1)], marks: [])
    let split = try #require(hiddenUpper[100])
    #expect(split.map(\.staffNumber) == [1, 2])
    #expect(!split[0].appearance.isVisible)
    #expect(split[1].appearance.isVisible)

    let joined = GrandStaffBarlineLayout.prepare(implicitTicks: [100],
        written: [bar(nil, direction: .backward), bar(nil, direction: .forward)], marks: [])
    let boundary = try #require(joined[100]?.first)
    #expect(joined[100]?.count == 1)
    #expect(boundary.staffNumber == nil)
    #expect(boundary.appearance.forward && boundary.appearance.backward)
    #expect(boundary.appearance.layers.first?.ink == .joinedRepeats)
    #expect(boundary.appearance.layers.first?.ink.strokes.count == 3)

    let conflicting = GrandStaffBarlineLayout.prepare(implicitTicks: [100],
        written: [bar("light-heavy", color: "#FF0000"), bar("heavy-light", color: "#0000FF")], marks: [])
    let layers = try #require(conflicting[100]?.first?.appearance.layers)
    #expect(layers.map(\.argb) == [0xFFFF0000, 0xFF0000FF])
    #expect(layers[0].offset + layers[0].ink.horizontalExtent < layers[1].offset - layers[1].ink.horizontalExtent)
}
