import MusicCore
@testable import PianoNotation
import Testing

@Test
func fingeringClustersRespectSourceOrderAndAlternateGroups() {
    func finger(_ text: String, substitute: Bool = false, alternate: Bool = false,
                placement: String? = nil) -> ScoreFingering {
        ScoreFingering(text: text, substitution: substitute ? .enabled : .unspecified,
            alternate: alternate ? .enabled : .unspecified, placementToken: placement, provenance: .score)
    }
    #expect(GrandStaffFingeringDisplay.clusters([]).isEmpty)
    #expect(GrandStaffFingeringDisplay.clusters([finger("1"), finger("2", substitute: true), finger("3")]).map(\.text) == ["1–2", "3"])
    #expect(GrandStaffFingeringDisplay.clusters([finger("1", substitute: true), finger("2"), finger("3", alternate: true)]).map(\.text) == ["1–2", "(3)"])
    #expect(GrandStaffFingeringDisplay.clusters([finger("1"), finger("2", substitute: true, alternate: true)]).map(\.text) == ["1", "(–2)"])
    #expect(GrandStaffFingeringDisplay.clusters([finger("1", placement: "above"), finger("2", substitute: true, placement: "below")]).map(\.text) == ["1", "–2"])
    #expect(GrandStaffFingeringDisplay.clusters([finger("1", alternate: true), finger("2", substitute: true, alternate: true)]).map(\.text) == ["(1–2)"])
}
