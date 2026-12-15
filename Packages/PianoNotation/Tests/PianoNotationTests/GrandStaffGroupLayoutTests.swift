import CoreGraphics
import MusicCore
import Testing
@testable import PianoNotation

private func nativeGroup(_ ordinal: Int, _ staves: [Int], time: Bool = false,
                         name: ScorePrintLayout.NameDisplay? = nil) -> ScoreStaffLayout.GroupSpan {
    .init(identity: .partGroup(sourceOrdinal: ordinal, number: "reused open token"),
        memberPartIDs: ["R", "L"], staffNumbers: staves, startTick: 0, endTick: 100,
        symbol: .init(kind: .square, topStaff: staves.min() ?? 1, bottomStaff: staves.max() ?? 1),
        name: name, hasGroupTime: time)
}
private func groupFrame(_ definitions: [Int: ScoreStaffLayout.Definition], _ groups: [ScoreStaffLayout.GroupSpan]) -> GrandStaffStaffGeometry.Frame {
    .init(state: .init(staves: definitions, groups: groups), origin: 0, gap: 4, unit: 1)
}

@Test(arguments: ["nested", "overlap", "reuse"])
private func partGroupNativeColumnsFollowVisibleIntervalsAndStableSourceIdentity(kind: String) {
    let definitions = Dictionary(uniqueKeysWithValues: (1...4).map { ($0, ScoreStaffLayout.Definition()) })
    let groups: [ScoreStaffLayout.GroupSpan] = switch kind {
    case "nested": [nativeGroup(0, [1, 2, 3, 4]), nativeGroup(1, [2, 3]), nativeGroup(2, [2, 3])]
    case "overlap": [nativeGroup(0, [1, 2, 3]), nativeGroup(1, [2, 3, 4])]
    default: [nativeGroup(0, [1, 2]), nativeGroup(3, [3, 4])]
    }
    let frame = groupFrame(definitions, groups)
    let actual = GrandStaffGroupLayout(frame: frame, abbreviations: false, metrics: .init())
    let reversed = GrandStaffGroupLayout(frame: groupFrame(definitions, Array(groups.reversed())), abbreviations: false, metrics: .init())
    #expect(actual.entries.count == groups.count)
    #expect(Dictionary(uniqueKeysWithValues: actual.entries.map { ($0.group.identity, $0.automaticX) })
        == Dictionary(uniqueKeysWithValues: reversed.entries.map { ($0.group.identity, $0.automaticX) }))
    for (index, entry) in actual.entries.enumerated() {
        for other in actual.entries.dropFirst(index + 1) {
            if !Set(entry.group.staffNumbers).isDisjoint(with: other.group.staffNumbers) {
                #expect(entry.automaticX != other.automaticX)
            } else if kind == "reuse" { #expect(entry.automaticX == other.automaticX) }
        }
    }
}

@Test(arguments: [50.0, 100.0, 150.0], [75.0, 100.0])
private func partGroupNativeMeterUsesOneUniformScaleAcrossActualStaffFrames(notation: Double, staff: Double) throws {
    let definition = ScoreStaffLayout.Definition(staffSizePercent: staff, notationSizePercent: notation)
    let frame = groupFrame([1: definition, 2: .init(lineCount: 3, staffSizePercent: 125, notationSizePercent: notation)],
        [nativeGroup(0, [1, 2], time: true)])
    let meter = ScoreMeter(beats: 4, beatType: 4)
    let value = try #require(GrandStaffGroupMeterInk.make([.init(id: "first", staff: 1, meter: meter)],
        frame: frame, metrics: .init()).first)
    let placed = try #require(value.placed(in: frame, metrics: .init()))
    let raw = try #require(GrandStaffMeterInk.make(meter)).path.boundingBoxOfPath
    let span = frame.staff(2).bottom - frame.staff(1).top
    let scale = Double(span) / 4 * notation / 100
    #expect(abs(placed.ink.bounds.height - raw.height * scale) < 1e-9)
    #expect(abs(placed.ink.bounds.width - raw.width * scale) < 1e-9)
    #expect(abs(placed.centerY - Double(span) / 2) < 1e-9)
    #expect(value.staffNumbers == [1, 2] && value.sourceIDs == ["first"])
}

@Test(arguments: [50.0, 100.0, 150.0])
private func partGroupNativeMeterWrittenOffsetsStayInGlobalTenths(notation: Double) throws {
    let frame = groupFrame([1: .init(staffSizePercent: 75, notationSizePercent: notation),
                            2: .init(staffSizePercent: 125, notationSizePercent: notation)],
        [nativeGroup(0, [1, 2], time: true)])
    func placement(_ x: Double, _ y: Double) throws -> GrandStaffGroupMeterInk.Placement {
        let meter = ScoreMeter(components: [.init(beatGroups: [3, 2], beatType: 8)], symbol: nil,
            isSenzaMisura: false, approximation: nil,
            style: .init(position: .init(defaultX: x, defaultY: y, relativeX: 5, relativeY: -7)))
        let value = try #require(GrandStaffGroupMeterInk.make([.init(id: "second", staff: 2, meter: meter)],
            frame: frame, metrics: .init()).first)
        return try #require(value.placed(in: frame, metrics: .init()))
    }
    let a = try placement(10, 20), b = try placement(20, 30)
    #expect(abs(a.ink.bounds.minX - 1.5) < 1e-9)
    #expect(abs(b.ink.bounds.minX - a.ink.bounds.minX - 1) < 1e-9)
    #expect(abs(b.ink.bounds.minY - a.ink.bounds.minY - 1) < 1e-9)
    #expect(a.centerY == b.centerY)
}

@Test
private func partGroupNativeDistinctMetersAndOwnersRemainRepresented() throws {
    let frame = groupFrame([1: .init(), 2: .init(), 3: .init()], [
        nativeGroup(0, [1, 2], time: true), nativeGroup(1, [2, 3], time: true)])
    let a = ScoreMeter(beats: 4, beatType: 4), b = ScoreMeter(beats: 6, beatType: 8)
    let values = GrandStaffGroupMeterInk.make([.init(id: "one", staff: 1, meter: a),
        .init(id: "two", staff: 2, meter: a), .init(id: "three", staff: 3, meter: b)], frame: frame, metrics: .init())
    #expect(values.map(\.meter) == [a, a, b])
    #expect(values.map(\.sourceIDs) == [["one", "two"], ["two"], ["three"]])
    let bounds = try values.map { try #require($0.placed(in: frame, metrics: .init())).ink.bounds }
    #expect(zip(bounds, bounds.dropFirst()).allSatisfy { $0.0.maxX < $0.1.minX })
    let explicit = ScoreMeter(components: a.components, symbol: nil, isSenzaMisura: false, approximation: nil,
        style: .init(position: .init(defaultY: 0)))
    let distinctOrigins = GrandStaffGroupMeterInk.make([.init(id: "top", staff: 1, meter: explicit),
        .init(id: "bottom", staff: 2, meter: explicit)], frame: frame, metrics: .init())
    #expect(distinctOrigins.prefix(2).map(\.ownerStaff) == [1, 2])
}

@Test(arguments: [0, 1, 3, 5])
private func partGroupNativeHiddenAndZeroHeightFramesDoNotInventMembers(lines: Int) {
    let hidden = ScoreStaffLayout.Definition(isVisible: false, reservesSpace: false)
    let frame = groupFrame([1: hidden, 2: .init(lineCount: lines), 3: .init(isPresent: false)],
        [nativeGroup(0, [1, 2, 3], time: true)])
    let meter = ScoreMeter(beats: 3, beatType: 4)
    let values = GrandStaffGroupMeterInk.make((1...3).map { .init(id: String($0), staff: $0, meter: meter) },
        frame: frame, metrics: .init())
    #expect(values.count == 1 && values.first?.sourceIDs == ["2"])
    #expect(values.first?.ownerStaff == 2 && values.first?.staffNumbers == [1, 2, 3])
    #expect(values.first?.placed(in: frame, metrics: .init()) != nil)
    #expect(GrandStaffGroupLayout(frame: frame, abbreviations: false, metrics: .init()).entries.isEmpty)
}

@Test(arguments: [900.0, Double.greatestFiniteMagnitude])
private func partGroupNativeExtremeFontsKeepSourceValuesAndSafeGeometry(points: Double) {
    let frame = groupFrame([1: .init(), 2: .init()], [nativeGroup(0, [1, 2], time: true)])
    let meter = ScoreMeter(components: [.init(beatGroups: [4], beatType: 4)], symbol: nil,
        isSenzaMisura: false, approximation: nil, style: .init(fontSize: .points(points)))
    let values = GrandStaffGroupMeterInk.make([.init(id: "large", staff: 1, meter: meter)], frame: frame, metrics: .init())
    #expect(meter.style.fontSize == .points(points))
    #expect(values.isEmpty == (points == Double.greatestFiniteMagnitude))
    let name = ScorePrintLayout.NameDisplay(isVisible: true, runs: [
        .init(text: "Piano", isAccidental: false, style: .init(fontSize: .points(points)))])
    #expect((GrandStaffNameDisplayInk.make(name, staffNumbers: [1, 2], metrics: .init()) == nil)
        == (points == Double.greatestFiniteMagnitude))
}

@Test
private func partGroupNativeExplicitLabelPointSizeRetainsItsCalibration() throws {
    let style = ScoreWrittenStyle(fontSize: .points(24))
    let source = ScorePrintLayout.NameDisplay(isVisible: true, runs: [
        .init(text: "B", isAccidental: false), .init(text: "flat", isAccidental: true, accidental: .standard(.flat), style: style)])
    let name = try #require(GrandStaffNameDisplayInk.make(source, staffNumbers: [1, 2], metrics: .init()))
    let originalPointInk = GrandStaffWrittenTextInk.measure(GrandStaffGlyphToken.accidentalFlat.glyph,
        attributes: style, musicFont: true, referenceEmStaffSpaces: 4)
    #expect(name.runs[1].ink.path == originalPointInk.path)
}

@Test
private func partGroupNativeFallbackHeaderMeasuresItsActualWrittenStaffGap() throws {
    let state = GrandStaffStaffGeometry.State(staves: [1: .init(), 2: .init()],
        groups: [nativeGroup(0, [1, 2], time: true)])
    let layout = GrandStaffNotationViewportLayoutService().makeLayout(
        size: .init(width: 1200, height: 900), items: [],
        context: .init(meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)]),
        staffState: state, writtenStaffDistances: [2: 20])
    let ink = try #require(layout.header.groupMeters.first?.placed(in: layout.staffGeometry.header, metrics: .init()))
    #expect(layout.header.width >= layout.header.meterOrigin + ink.ink.bounds.maxX + 0.8 - 1e-9)
}
