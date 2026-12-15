
import Foundation
import HappyPianistTestFixtures
import MusicCore
@testable import PianoNotation
import Testing

extension GrandStaffUnpitchedIntegrationTests {
    @Test(arguments: ["default-five-lines", "default-one-line", "explicit-five-lines"], [false, true])
    func unpitchedOriginalAuditInputsRemainVisibleAndSilent(name: String, timewise: Bool) async throws {
        let prefix = "unpitched-\(name)-\(timewise ? "timewise" : "partwise")"
        func fixture(_ variant: String) throws -> String {
            try String(contentsOf: HappyPianistTestFixtures.url(
                named: "Notation/Unpitched/\(prefix)-\(variant).musicxml"), encoding: .utf8)
        }
        let hidden = try await snapshot(fixture("hidden-control"), name: prefix + "-hidden-control",
            tick: ScoreTimebase.ticksPerQuarter)
        let actual = try await snapshot(fixture("actual"), name: prefix + "-actual",
            tick: ScoreTimebase.ticksPerQuarter)
        let pitched = try await snapshot(fixture("pitched-control"), name: prefix + "-pitched-control",
            tick: ScoreTimebase.ticksPerQuarter)
        #expect(hidden.scroll.red == 0)
        #expect(hidden.paperRed == 0)
        #expect(pitched.scroll.red > 0)
        #expect(pitched.paperRed > 0)
        #expect(actual.source.notes.count == 2)
        #expect(actual.source.notes.last?.writtenPitch == nil)
        #expect(actual.source.notes.last?.unpitched != nil)
        #expect(actual.source.notes.last?.isRest == false)
        let targetID = try #require(actual.written.notationProjection.performedOccurrences.last?.id.description)
        let target = try #require(actual.presentation.notationLayout.items.first { $0.id == targetID })
        #expect(target.staffStep == (name == "explicit-five-lines" ? 6 : name == "default-one-line" ? 0 : 4))
        #expect(actual.scroll.red > 0)
        #expect(actual.paperRed > 0)
        let performed = try await performance(actual.source)
        let control = try await performance(hidden.source)
        #expect(performed.performancePlan.noteEvents.map(\.midiNote) == [60])
        #expect(performed.performancePlan.noteEvents == control.performancePlan.noteEvents)
        #expect(performed.performancePlan.controllerEvents == control.performancePlan.controllerEvents)
        #expect(performed.performancePlan.tempoEvents == control.performancePlan.tempoEvents)
        #expect(performed.performancePlan.annotations == control.performancePlan.annotations)
        #expect(performed.performancePlan.approximations == control.performancePlan.approximations)
        #expect(performed.performancePlan.physicalKeyPlan == control.performancePlan.physicalKeyPlan)
        #expect(performed.writtenNotationProjection.sourceNotes == actual.written.notationProjection.sourceNotes)
        #expect(performed.notationProjection.performedOccurrences.last?.performanceEventIDs.isEmpty == true)
    }
}
