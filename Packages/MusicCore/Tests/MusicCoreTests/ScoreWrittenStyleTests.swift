import Foundation
import MusicCore
import Testing

@Test func declaredUnknownStyleResetsOnlyItsInheritedProperties() {
    let inherited = ScoreWrittenStyle(position: .init(defaultX: 10, relativeY: 8), color: 0xFF123456,
        fontFamilies: ["TimesNewRomanPSMT"], fontSize: .points(12), fontWeight: .bold)
    let absent = inherited.merging(.init())
    #expect(absent == inherited)
    let reset = inherited.merging(.init(declaredFields: [.defaultX, .color, .fontSize, .fontWeight]))
    #expect(reset.position.defaultX == nil && reset.position.relativeY == 8)
    #expect(reset.color == nil && reset.fontSize == nil && reset.fontWeight == nil)
    #expect(reset.fontFamilies == ["TimesNewRomanPSMT"])
    #expect(reset.declaredFields.isSuperset(of: [.defaultX, .color, .fontSize, .fontWeight]))
    let restored = reset.merging(.init(color: 0x00123456, fontWeight: .normal))
    #expect(restored.color == 0x00123456 && restored.fontWeight == .normal)
    #expect(restored.fontSize == nil && restored.position.relativeY == 8)
}

@Test func typedStylePresenceFollowsMutationAndSemanticEquality() {
    var implicit = ScoreWrittenStyle(fontWeight: .bold)
    let explicit = ScoreWrittenStyle(fontWeight: .bold, declaredFields: [.fontWeight])
    #expect(implicit == explicit)
    #expect(Set([implicit, explicit]).count == 1)
    implicit.fontWeight = nil
    #expect(implicit.declaredFields.isEmpty)
    var reset = explicit
    reset.fontWeight = nil
    #expect(reset.declaredFields == [.fontWeight])
    #expect(ScoreWrittenStyle(fontWeight: .bold).merging(reset).fontWeight == nil)
    reset.declaredFields.remove(.fontWeight)
    #expect(ScoreWrittenStyle(fontWeight: .bold).merging(reset).fontWeight == .bold)
}

@Test func lineAndEditorialResetsRetainExplicitPresence() {
    let line = ScoreLineAppearance(style: .init(color: 0xFF123456), lineType: .dashed,
        width: 2, dashLength: 7, spaceLength: 4)
    let reset = line.merging(.init(style: .init(declaredFields: [.color]),
        declaredFields: [.lineType, .dashLength]))
    #expect(reset.lineType == nil && reset.dashLength == nil && reset.style.color == nil)
    #expect(reset.width == 2 && reset.spaceLength == 4)
    let editorial = ScoreEditorial(level: .init(text: "local",
        display: .init(parenthesized: false, size: nil, hasSize: true)),
        inheritedLevels: [.init(text: "inherited",
            display: .init(parenthesized: true, bracketed: true, size: .cue))])
    #expect(editorial.display.parenthesized == false && editorial.display.bracketed == true)
    #expect(editorial.display.hasSize && editorial.display.size == nil && !editorial.display.isEmpty)
    #expect(ScoreNoteAppearance(editorial: editorial).effectiveSize(isGrace: false, isCue: false) == .full)
    #expect(ScoreNoteAppearance(editorial: editorial).effectiveSize(isGrace: true, isCue: false) == .grace)
}

@Test func coreDoesNotInferPianoStavesOrClefScopeFromSourceLabels() {
    let event = ScoreClefEvent(tick: 0, signToken: "G", line: 2, octaveChange: nil,
        numberToken: "2", scope: .init(partID: "P1", staff: nil, voice: nil))
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [], clefEvents: [event])
    #expect(timeline.displayStaffScopes.isEmpty)
    #expect(timeline.clef(atTick: 0, partID: "P1", staffNumber: 1) == nil)
    #expect(timeline.clef(atTick: 0, partID: "P1", staffNumber: 2) == nil)
    #expect(ScoreStaffLayout().definition(staffNumber: 1, atTick: 0) == nil)
    #expect(ScoreStaffLayout().symbols(atTick: 0).isEmpty)
}

@Test func fingeringOpaqueWireRemainsSeparateFromRuntimeAppearance() throws {
    let oldWire = Data(#"{"alternate":{"unsupported":{"sourceToken":"future"}},"hand":{"left":{}},"placementToken":"above","provenance":"score","substitution":{"enabled":{}},"text":"1"}"#.utf8)
    let value = ScoreFingering(text: " 1 ", substitution: .enabled,
        alternate: .unsupported(sourceToken: "future"), placementToken: " above ",
        hand: .left, provenance: .score)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    #expect(try encoder.encode(value) == oldWire)
    #expect(try JSONDecoder().decode(ScoreFingering.self, from: oldWire) == value)
    #expect(try encoder.encode(JSONDecoder().decode(ScoreFingering.self, from: oldWire)) == oldWire)
    let appearance = ScoreFingeringAppearance(style: .init(placement: .below))
    let written = ScoreWrittenFingering(fingering: value, appearance: appearance)
    #expect(written.fingering.sourceID == nil)
    #expect(written.appearance.style.placement == .below && written.fingering.placementToken == "above")
    #expect(try encoder.encode(written.fingering) == oldWire)
    #expect(written != ScoreWrittenFingering(fingering: value, appearance: .init(style: .init(placement: .above))))
    #expect(written.fingering == value)
    #expect(value != ScoreFingering(text: "1", substitution: .enabled,
        alternate: .unsupported(sourceToken: "future"), placementToken: "below",
        hand: .left, provenance: .score))
    let uppercase = ScoreFingering(sourceID: value.sourceID, text: value.text,
        substitution: value.substitution, alternate: value.alternate, placementToken: "ABOVE",
        hand: value.hand, provenance: value.provenance)
    #expect(Set([value, uppercase]).count == 2)
    let resolved = ScoreWrittenFingering(fingering: value,
        appearance: .init(style: .init(placement: .unsupported("BELOW")), resolvedPlacement: .below))
    #expect(Set([written.fingering, resolved.fingering]).count == 1)
    #expect(try encoder.encode(resolved.fingering) == oldWire)
}

@Test func fingeringEffectivePlacementUsesTypedFactsWithoutInterpretingGroupingLabels() {
    for placement in [ScorePlacement.above, .below] {
        #expect(ScoreFingeringAppearance(style: .init(placement: placement)).resolvedPlacement == placement)
    }
    for placement: ScorePlacement? in [nil, .unsupported("below"), .unsupported("BELOW"), .unsupported(" above ")] {
        #expect(ScoreFingeringAppearance(style: .init(placement: placement)).resolvedPlacement == nil)
    }
    let effective = ScoreFingeringAppearance(style: .init(placement: .unsupported("BELOW")),
        resolvedPlacement: .below)
    #expect(effective.style.placement == .unsupported("BELOW"))
    #expect(effective.resolvedPlacement == .below)
}
