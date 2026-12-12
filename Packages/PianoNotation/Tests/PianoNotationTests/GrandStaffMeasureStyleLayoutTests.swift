import MusicCore
@testable import PianoNotation
import Testing

@Test func measureRepeatNumberDefaultsRespectExplicitFontWeightReset() throws {
    func symbol(_ style: ScoreWrittenStyle) throws -> GrandStaffMeasureStyleLayout.Symbol {
        let spans = (0..<2).map { index in
            let measure = ScoreMeasureSpan(partID: "P1", measureNumber: index + 1,
                sourceMeasureIndex: index, sourceMeasureNumberToken: String(index + 1), occurrenceIndex: 0,
                startTick: index * 480, endTick: (index + 1) * 480)
            return ScoreMeasureStyleSpan(
                declarationMeasureID: .init(partID: "P1", sourceMeasureIndex: 0),
                declarationOrdinal: 0, measure: measure, staff: 1,
                startTick: measure.startTick, endTick: measure.endTick, groupOffset: index,
                kind: .measureRepeat(count: 2, slashes: 2), excludedVoices: [], style: style, meter: nil)
        }
        return try #require(GrandStaffMeasureStyleLayout.prepare(
            .init(sourceNotes: [], measureStyleSpans: spans)).symbols.first)
    }
    let absent = try symbol(.init())
    let bold = try symbol(.init(fontWeight: .bold))
    let normal = try symbol(.init(fontWeight: .normal))
    let reset = try symbol(.init(declaredFields: [.fontWeight]))
    #expect(!reset.path.isEmpty)
    #expect(absent.path == bold.path)
    #expect(reset.path == normal.path)
    #expect(reset.path != bold.path)
    #expect(reset.startTick == 0 && reset.endTick == 960)
}
