import MusicXML
import MusicCore
import ScorePreparation
import Testing

@Test
func scorePreparationOptionsKeepWrittenAndReferencePolicies() {
    #expect(ScorePreparationOptions.written.scoreOrder == .written)
    #expect(ScorePreparationOptions.referencePlayback.scoreOrder == .performed)
    #expect(ScorePreparationOptions.r1ReferencePlayback.scoreOrder == .performed)
    #expect(ScorePreparationOptions.written.interpretationProfile == .generic)
    #expect(ScorePreparationOptions.referencePlayback.interpretationProfile == .generic)
    #expect(ScorePreparationOptions.r1ReferencePlayback.interpretationProfile == .r1PianoReference)

    let profile = MusicXMLInterpretationProfile.generic
    #expect(profile.id == "generic-score-v1")
    #expect(profile.staccatissimoDurationMultiplier == 0.25)
    #expect(profile.staccatoDurationMultiplier == 0.5)
    #expect(profile.tenutoDurationMultiplier == 1)
    #expect(profile.detachedLegatoDurationMultiplier == 0.75)
    #expect(profile.marcatoDurationMultiplier == 0.75)
    #expect(profile.breathGapTicks == ScoreTimebase.ticksPerQuarter / 8)
    #expect(profile.caesuraPauseTicks == ScoreTimebase.ticksPerQuarter / 2)
    #expect(profile.ornamentSubdivisionTicks == ScoreTimebase.ticksPerQuarter / 8)
    #expect(profile.unmeasuredTremoloSubdivisionTicks == ScoreTimebase.ticksPerQuarter / 8)
    #expect(profile.glissandoPitchPolicy == .chromatic)
    #expect(profile.fermataExtraDurationMultiplier == 0.5)
}
