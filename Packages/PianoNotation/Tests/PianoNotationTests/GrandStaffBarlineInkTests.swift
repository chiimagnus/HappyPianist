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
    func bar(_ style: ScoreWrittenBarline.Style, staff: Int? = nil, color: UInt32? = nil,
             direction: ScoreWrittenBarline.RepeatDirection? = nil) -> ScoreWrittenBarline {
        .init(measureOccurrenceID: source, sourceOrdinal: 0, tick: 100,
              staff: staff, location: .right, style: style,
              color: color, repeatDirection: direction)
    }

    let hiddenUpper = GrandStaffBarlineLayout.prepare(implicitTicks: [100],
        written: [bar(.none, staff: 1)], marks: [])
    let split = try #require(hiddenUpper[100])
    #expect(split.map(\.staffNumbers) == [[1], [2]])
    #expect(!split[0].appearance.isVisible)
    #expect(split[1].appearance.isVisible)

    let joined = GrandStaffBarlineLayout.prepare(implicitTicks: [100],
        written: [bar(.lightHeavy, direction: .backward), bar(.heavyLight, direction: .forward)], marks: [])
    let boundary = try #require(joined[100]?.first)
    #expect(joined[100]?.count == 1)
    #expect(boundary.staffNumbers == [1, 2] && boundary.connection == .yes)
    #expect(boundary.appearance.forward && boundary.appearance.backward)
    #expect(boundary.appearance.layers.first?.ink == .joinedRepeats())
    #expect(boundary.appearance.layers.first?.ink.strokes.count == 3)

    let conflicting = GrandStaffBarlineLayout.prepare(implicitTicks: [100],
        written: [bar(.lightHeavy, color: 0xFFFF0000), bar(.heavyLight, color: 0xFF0000FF)], marks: [])
    let layers = try #require(conflicting[100]?.first?.appearance.layers)
    #expect(layers.map(\.argb) == [0xFFFF0000, 0xFF0000FF])
    #expect(layers[0].offset + layers[0].ink.horizontalExtent < layers[1].offset - layers[1].ink.horizontalExtent)
}

@Test
func repeatWingsAttachToTheirOwnFullStrokesAndReserveInk() throws {
    let measure = ScoreMeasureOccurrenceID(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 1), occurrenceIndex: 0)
    func bar(_ direction: ScoreWrittenBarline.RepeatDirection?, _ wing: ScoreWrittenBarline.RepeatWing,
             style: ScoreWrittenBarline.Style, staff: Int? = nil, color: UInt32? = nil) -> ScoreWrittenBarline {
        .init(measureOccurrenceID: measure, sourceOrdinal: 0, tick: 100, staff: staff,
              location: .right, style: style, color: color,
              repeatDirection: direction, repeatWing: wing)
    }
    func appearances(_ bars: [ScoreWrittenBarline]) -> [GrandStaffBarlineAppearance] {
        GrandStaffBarlineLayout.prepare(implicitTicks: [100], written: bars, marks: [])[100, default: []].map(\.appearance)
    }
    for direction in [ScoreWrittenBarline.RepeatDirection.forward, .backward] {
        for wing in ScoreWrittenBarline.RepeatWing.allCases {
            let fact = bar(direction, wing, style: direction == .forward ? .heavyLight : .lightHeavy, color: 0xFFFF0000)
            #expect(fact.repeatWing == wing)
            let appearance = try #require(appearances([fact]).first)
            let expected = wing == .none ? 0 : (wing == .doubleStraight || wing == .doubleCurved ? 2 : 1)
            #expect(appearance.wings.count == expected)
            for item in appearance.wings {
                #expect(item.direction == direction)
                #expect(item.argb == 0xFFFF0000)
                #expect(item.curved == (wing == .curved || wing == .doubleCurved))
                #expect(item.horizontalExtent <= appearance.horizontalExtent)
                #expect(appearance.layers.contains { layer in
                    layer.ink.strokes.contains { $0.offset + layer.offset == item.offset && $0.width == item.width }
                })
            }
            if expected == 2 { #expect(appearance.wings.map(\.width) == [0.5, 0.16]) }
        }
    }
    #expect(appearances([bar(.backward, .curved, style: .none)]).first?.wings.isEmpty == true)
    #expect(appearances([bar(.backward, .curved, style: .short)]).first?.wings.isEmpty == true)
    let joined = try #require(appearances([bar(.backward, .doubleCurved, style: .lightHeavy), bar(.forward, .straight, style: .heavyLight)]).first)
    #expect(joined.layers.first?.ink == .joinedRepeats())
    #expect(joined.wings.count == 3)
    #expect(joined.wings.filter { $0.direction == .forward }.map(\.offset) == [0])
    #expect(joined.wings.filter { $0.direction == .backward }.map(\.offset) == [0, -0.73])
    let hiddenAtJoin = appearances([bar(.backward, .none, style: .lightHeavy), bar(.forward, .none, style: .heavyLight), bar(.forward, .curved, style: .none)])
    #expect(hiddenAtJoin.first?.layers.first?.ink == .joinedRepeats())
    #expect(hiddenAtJoin.first?.wings.isEmpty == true)
    let split = appearances([bar(.forward, .straight, style: .heavyLight, staff: 1), bar(.backward, .curved, style: .lightHeavy, staff: 2)])
    #expect(split.count == 2)
    #expect(split[0].wings.first?.direction == .forward)
    #expect(split[1].wings.first?.direction == .backward)
    #expect(GrandStaffEngravingMetrics().bounds(for: .repeatDot) == GrandStaffEngravingMetrics().bounds(for: .augmentationDot))
}

@Test(arguments: [ScoreWrittenBarline.Location.left, .middle, .right],
    [ScoreWrittenBarline.RepeatDirection.forward, .backward])
func typedRepeatOwnsItsInkAtEveryWrittenLocation(location: ScoreWrittenBarline.Location,
    direction: ScoreWrittenBarline.RepeatDirection) throws {
    let measure = ScoreMeasureOccurrenceID(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 1), occurrenceIndex: 0)
    for staff in [nil, 1, 2] as [Int?] {
        let bar = ScoreWrittenBarline(measureOccurrenceID: measure, sourceOrdinal: 0, tick: 100,
            staff: staff, location: location, style: direction == .forward ? .heavyLight : .lightHeavy,
            color: 0xFFFF0000, repeatDirection: direction, repeatWing: .curved, sourceElementPath: [1, 3])
        let mark = ScoreNotationProjection.Mark(id: "projected", tick: bar.tick, staff: staff, voice: nil,
            kind: direction == .forward ? .repeatForward : .repeatBackward, text: nil, placement: nil,
            sourceLocation: bar.sourceLocation)
        let expected = GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [bar], marks: [])
        #expect(GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [bar], marks: [mark]) == expected)
        let independent = GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [], marks: [mark])
        #expect(independent[100, default: []].contains { boundary in
            direction == .forward ? boundary.appearance.forward : boundary.appearance.backward
        })
    }
}

@Test
func longIndependentMeasureBoundariesKeepTheirOwnLatestDeclarations() throws {
    let count = 512
    let measures: [ScoreMeasureSpan] = (0..<count).flatMap { index in
        ["R", "L"].map { part in
            .init(partID: part, measureNumber: index + 1, sourceMeasureIndex: index,
                  sourceMeasureNumberToken: nil, occurrenceIndex: index,
                  startTick: index * 480, endTick: (index + 1) * 480)
        }
    }
    var independent = ScorePrintLayout.Measure()
    independent.isNonControlling = true
    let written = GrandStaffWrittenMeasureLayout(measures: measures,
        printLayout: .init(measures: [measures[2].sourceMeasureID: independent]))
    let spans: [ScoreStaffLayout.StaffSpan] = measures.flatMap { measure -> [ScoreStaffLayout.StaffSpan] in
        [0, 1, 2].map { ordinal in
            .init(staffNumber: measure.partID == "R" ? 1 : 2, partID: measure.partID,
                  startTick: measure.startTick + ordinal * 160,
                  endTick: measure.startTick + (ordinal + 1) * 160,
                  definition: .init(lineCount: ordinal == 1 ? 3 : 5),
                  sourceLocation: .init(measure: measure.occurrenceID, elementPath: [ordinal]))
        }
    }
    let staffLayout = ScoreStaffLayout(staffSpans: spans, measureSpans: measures)
    let boundaries = GrandStaffBarlineLayout.prepare(implicitTicks: [], written: [], marks: [],
        staffLayout: staffLayout, measures: measures, writtenMeasures: written)
    let anchors = boundaries.values.flatMap { $0 }.flatMap(\.staffAnchors)
    #expect(anchors.count == count * 2)
    let expected = Set(measures.map { ScoreSourceLocation(measure: $0.occurrenceID, elementPath: [2]) })
    #expect(Set(anchors.compactMap(\.sourceLocation)) == expected)
    #expect(anchors.allSatisfy { anchor in
        guard let source = anchor.sourceLocation else { return false }
        return source.measure.sourceMeasureID.partID == (anchor.staff == 1 ? "R" : "L")
            && anchor.tick == (source.measure.occurrenceIndex + 1) * 480
    })
}
