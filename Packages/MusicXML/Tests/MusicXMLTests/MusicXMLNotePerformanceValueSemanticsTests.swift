import Foundation
import MusicXML
import Testing

@Test(arguments: Array(0..<16))
func notePerformanceRetainsEachOptionalPresenceCombination(mask: Int) {
    let attack: MusicXMLProjectedDecimal? = (mask & 1) == 0 ? nil : performanceValue(nil, lexical: nil, ticks: nil)
    let release: MusicXMLProjectedDecimal? = (mask & 2) == 0 ? nil : performanceValue(-2.5, lexical: " -2.5000 ", ticks: -10)
    let dynamics: MusicXMLScalar? = (mask & 4) == 0 ? nil : .init(value: nil)
    let grace: MusicXMLGrace? = (mask & 8) == 0 ? nil : .init()
    let constructed = MusicXMLNotePerformance(attack: attack, release: release, dynamics: dynamics, grace: grace)
    #expect(constructed.attack == attack)
    #expect(constructed.release == release)
    #expect(constructed.dynamics == dynamics)
    #expect(constructed.grace == grace)

    var assigned = MusicXMLNotePerformance()
    assigned.attack = attack
    assigned.release = release
    assigned.dynamics = dynamics
    assigned.grace = grace
    #expect(assigned == constructed)

    let retained = assigned
    assigned.attack = nil
    assigned.release = nil
    assigned.dynamics = nil
    assigned.grace = nil
    #expect(assigned == MusicXMLNotePerformance())
    #expect(assigned.attack == nil && assigned.release == nil && assigned.dynamics == nil && assigned.grace == nil)
    #expect(retained.attack == attack)
    #expect(retained.release == release)
    #expect(retained.dynamics == dynamics)
    #expect(retained.grace == grace)

    assigned.attack = attack
    assigned.release = release
    assigned.dynamics = dynamics
    assigned.grace = grace
    #expect(assigned == constructed)
}

@Test func notePerformanceCopiesKeepNestedGraceAndWritableKeyPathsIndependent() throws {
    let original = completePerformanceValue()
    let originalGrace = try #require(original.grace)
    var changed = original
    changed.attack = nil
    changed[keyPath: \.release] = performanceValue(nil, lexical: "", ticks: nil)
    changed.dynamics = .init(value: -0.0, lexicalValue: "-0.0")
    changed.grace?.slash = false
    changed.grace?.stealTimePrevious = .init(value: 0.875, lexicalValue: "0.8750")
    changed.grace?.stealTimeFollowing = nil
    changed.grace?.makeTime = performanceValue(-1.25, lexical: "-1.250", ticks: -5)

    #expect(original == completePerformanceValue())
    #expect(original.grace == originalGrace)
    #expect(changed.attack == nil)
    #expect(changed.release?.quantity.lexicalValue == "")
    #expect(changed.release?.quantity.units == nil)
    #expect(changed.release?.quantity.sourceReference == original.release?.quantity.sourceReference)
    #expect(changed.dynamics?.value?.bitPattern == Double(-0.0).bitPattern)
    #expect(changed.grace?.slash == false)
    #expect(changed.grace?.stealTimePrevious == .init(value: 0.875, lexicalValue: "0.8750"))
    #expect(changed.grace?.stealTimeFollowing == nil)
    #expect(changed.grace?.makeTime == performanceValue(-1.25, lexical: "-1.250", ticks: -5))
    #expect(changed != original)

    var nested = try #require(changed.grace)
    nested.makeTime = nil
    #expect(changed.grace?.makeTime != nil)
    changed.grace = nested
    #expect(changed.grace?.makeTime == nil)
    #expect(original.grace == originalGrace)
}

@Test(arguments: [
    UInt64(0x7ff8_0000_0000_0042),
    UInt64(0x7ff0_0000_0000_0000),
    UInt64(0xfff0_0000_0000_0000),
    UInt64(0x0000_0000_0000_0000),
    UInt64(0x8000_0000_0000_0000),
])
func notePerformancePublicNonfiniteValuesKeepBitsAndScalarEquality(bits: UInt64) {
    let number = Double(bitPattern: bits)
    let projected = performanceValue(number, lexical: "edge", ticks: 9)
    let scalar = MusicXMLScalar(value: number, lexicalValue: "edge")
    let original = MusicXMLNotePerformance(
        attack: projected, release: projected, dynamics: scalar,
        grace: .init(stealTimePrevious: scalar, stealTimeFollowing: scalar, makeTime: projected))
    let sharedCopy = original
    #expect((original == sharedCopy) == !number.isNaN)

    var independentlyChanged = sharedCopy
    independentlyChanged.grace?.slash = true
    independentlyChanged.grace?.slash = false
    #expect((independentlyChanged == original) == !number.isNaN)

    for value in [original, sharedCopy, independentlyChanged] {
        #expect(value.attack?.quantity.units?.bitPattern == bits)
        #expect(value.release?.quantity.units?.bitPattern == bits)
        #expect(value.dynamics?.value?.bitPattern == bits)
        #expect(value.grace?.stealTimePrevious?.value?.bitPattern == bits)
        #expect(value.grace?.stealTimeFollowing?.value?.bitPattern == bits)
        #expect(value.grace?.makeTime?.quantity.units?.bitPattern == bits)
        #expect(value.attack?.quantity.lexicalValue == "edge")
        #expect(value.release?.quantity.lexicalValue == "edge")
        #expect(value.dynamics?.lexicalValue == "edge")
        #expect(value.grace?.makeTime?.quantity.divisions == projected.quantity.divisions)
        #expect(value.grace?.makeTime?.quantity.sourceReference == projected.quantity.sourceReference)
    }

    if number == 0 {
        let positive = MusicXMLNotePerformance(dynamics: .init(value: 0, lexicalValue: "zero"))
        let negative = MusicXMLNotePerformance(dynamics: .init(value: -0.0, lexicalValue: "zero"))
        #expect(positive == negative)
        #expect(positive.dynamics?.value?.bitPattern == Double(0).bitPattern)
        #expect(negative.dynamics?.value?.bitPattern == Double(-0.0).bitPattern)
    }
}

@Test(arguments: ["release", "dynamics", "grace"])
func notePerformanceEqualityChecksAChangedFieldAfterAnEqualAttack(field: String) {
    let original = completePerformanceValue()
    var changed = original
    switch field {
    case "release":
        changed.release = performanceValue(-3.5, lexical: "-3.5000", ticks: -14)
        #expect(changed.dynamics == original.dynamics && changed.grace == original.grace)
    case "dynamics":
        changed.dynamics = .init(value: 88.5, lexicalValue: "88.5000")
        #expect(changed.release == original.release && changed.grace == original.grace)
    case "grace":
        changed.grace?.slash = false
        #expect(changed.release == original.release && changed.dynamics == original.dynamics)
    default:
        Issue.record("Unexpected field: \(field)")
        return
    }
    #expect(changed.attack == original.attack)
    #expect(changed != original)
    #expect(original != changed)
    #expect(original == completePerformanceValue())
}

@Test(arguments: Array(0..<6))
func notePerformanceSingleNaNLeafRemainsNonreflexiveAcrossCopies(leaf: Int) {
    let bits = UInt64(0x7ff8_0000_0000_0042)
    let number = Double(bitPattern: bits)
    var original = completePerformanceValue()
    var expectedBits: [UInt64?] = [
        original.attack?.quantity.units?.bitPattern,
        original.release?.quantity.units?.bitPattern,
        original.dynamics?.value?.bitPattern,
        original.grace?.stealTimePrevious?.value?.bitPattern,
        original.grace?.stealTimeFollowing?.value?.bitPattern,
        original.grace?.makeTime?.quantity.units?.bitPattern,
    ]
    switch leaf {
    case 0: original.attack = performanceValue(number, lexical: "nan-attack", ticks: 3)
    case 1: original.release = performanceValue(number, lexical: "nan-release", ticks: -10)
    case 2: original.dynamics = .init(value: number, lexicalValue: "nan-dynamics")
    case 3: original.grace?.stealTimePrevious = .init(value: number, lexicalValue: "nan-previous")
    case 4: original.grace?.stealTimeFollowing = .init(value: number, lexicalValue: "nan-following")
    case 5: original.grace?.makeTime = performanceValue(number, lexical: "nan-make-time", ticks: 1)
    default:
        Issue.record("Unexpected numeric leaf: \(leaf)")
        return
    }
    expectedBits[leaf] = bits
    let sharedCopy = original
    var independentlyChanged = original
    independentlyChanged.grace?.slash = false
    independentlyChanged.grace?.slash = true

    #expect(original != original)
    #expect(sharedCopy != original && original != sharedCopy)
    #expect(independentlyChanged != original && original != independentlyChanged)
    #expect(independentlyChanged != independentlyChanged)
    for value in [original, sharedCopy, independentlyChanged] {
        let actualBits: [UInt64?] = [
            value.attack?.quantity.units?.bitPattern,
            value.release?.quantity.units?.bitPattern,
            value.dynamics?.value?.bitPattern,
            value.grace?.stealTimePrevious?.value?.bitPattern,
            value.grace?.stealTimeFollowing?.value?.bitPattern,
            value.grace?.makeTime?.quantity.units?.bitPattern,
        ]
        #expect(actualBits == expectedBits)
        #expect(value.grace?.slash == true)
    }
}

@Test func notePerformanceValuesTransferAcrossATaskWithoutSharingMutation() async {
    let original = completePerformanceValue()
    let transferred = await Task.detached { @Sendable () -> MusicXMLNotePerformance in
        var received = original
        received.attack = nil
        received.grace?.slash = false
        received.grace?.stealTimePrevious = .init(value: 1.25, lexicalValue: "1.250")
        return received
    }.value

    #expect(original == completePerformanceValue())
    #expect(transferred.attack == nil)
    #expect(transferred.release == original.release)
    #expect(transferred.dynamics == original.dynamics)
    #expect(transferred.grace?.slash == false)
    #expect(transferred.grace?.stealTimePrevious == .init(value: 1.25, lexicalValue: "1.250"))
    #expect(transferred.grace?.makeTime == original.grace?.makeTime)
}

@Test func repeatedParsedNotesKeepSourceAndOtherVisitWhenOnePerformanceChanges() throws {
    let data = Data("""
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Flute</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>4</divisions></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note attack="-0.125" release="0.375" dynamics="87.5">
          <grace slash="yes" steal-time-previous="12.5" make-time="0.25"/>
          <pitch><step>F</step><octave>4</octave></pitch><type>eighth</type>
        </note>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
        <barline location="right"><repeat direction="backward"/></barline>
      </measure></part>
    </score-partwise>
    """.utf8)
    let source = try MusicXMLParser(ticksPerQuarter: 16).parse(data: data)
    try #require(source.notes.count == 2 && source.notes[0].isGrace)
    let sourceID = try #require(source.notes[0].sourceID)
    let originalPerformance = source.notes[0].performance
    try #require(originalPerformance.grace?.makeTime != nil)
    #expect(originalPerformance.attack?.quantity.lexicalValue == "-0.125")
    #expect(originalPerformance.release?.quantity.lexicalValue == "0.375")
    #expect(originalPerformance.dynamics?.lexicalValue == "87.5")
    #expect(originalPerformance.grace?.makeTime?.quantity.lexicalValue == "0.25")

    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    try #require(expansion.didExpand && expansion.approximationReason == nil)
    try #require(expansion.score.notes.count == 4)
    let visits = expansion.score.notes.indices.filter { expansion.score.notes[$0].sourceID == sourceID }
    try #require(visits.count == 2)
    let first = visits[0]
    let other = visits[1]
    let before = expansion.score
    #expect(before.notes[first].performance == originalPerformance)
    #expect(before.notes[other].performance == originalPerformance)

    var changedPerformance = before.notes[first].performance
    changedPerformance.attack = nil
    changedPerformance.release = performanceValue(0.625, lexical: "0.6250", ticks: 4)
    changedPerformance.dynamics = .init(value: -0.0, lexicalValue: "-0.0")
    changedPerformance.grace?.slash = false
    changedPerformance.grace?.stealTimeFollowing = .init(value: 3.125, lexicalValue: "3.125")
    changedPerformance.grace?.makeTime = performanceValue(0.5, lexical: "0.50", ticks: 2)
    var edited = before
    edited.notes[first] = replacingPerformance(before.notes[first], with: changedPerformance)

    #expect(source.notes[0].performance == originalPerformance)
    #expect(edited.notes[other] == before.notes[other])
    #expect(edited.notes[first].performance == changedPerformance)
    #expect(replacingPerformance(edited.notes[first], with: originalPerformance) == before.notes[first])
    #expect(edited.source == source.source && source.source?.originalData == data)
    for index in before.notes.indices where index != first {
        #expect(edited.notes[index] == before.notes[index])
    }

    changedPerformance.attack = nil
    changedPerformance.release = nil
    changedPerformance.dynamics = nil
    changedPerformance.grace = nil
    edited.notes[first] = replacingPerformance(edited.notes[first], with: changedPerformance)
    #expect(edited.notes[first].performance == MusicXMLNotePerformance())
    #expect(source.notes[0].performance == originalPerformance)
    #expect(edited.notes[other] == before.notes[other])

    changedPerformance.attack = originalPerformance.attack
    changedPerformance.release = originalPerformance.release
    changedPerformance.dynamics = originalPerformance.dynamics
    changedPerformance.grace = originalPerformance.grace
    edited.notes[first] = replacingPerformance(edited.notes[first], with: changedPerformance)
    #expect(edited == before)
    #expect(source.source?.originalData == data)
}

private func performanceValue(_ units: Double?, lexical: String?, ticks: Int?) -> MusicXMLProjectedDecimal {
    .init(quantity: .init(
        units: units,
        divisions: .init(unitsPerQuarter: 7, lexicalValue: "007",
                         sourceReference: .init(originalElementPath: [1, 2], partwiseElementPath: [3, 4])),
        lexicalValue: lexical,
        sourceReference: .init(originalElementPath: [5, 6, 7], partwiseElementPath: [8, 9, 10])),
        ticks: ticks)
}

private func completePerformanceValue() -> MusicXMLNotePerformance {
    .init(
        attack: performanceValue(0.1, lexical: "0.10000000000000001", ticks: 3),
        release: performanceValue(-2.5, lexical: "-2.5000", ticks: -10),
        dynamics: .init(value: 87.5, lexicalValue: " 87.5000 "),
        grace: .init(slash: true,
                     stealTimePrevious: .init(value: 12.5, lexicalValue: "12.50"),
                     stealTimeFollowing: .init(value: nil, lexicalValue: " unsupported "),
                     makeTime: performanceValue(0.25, lexical: "0.250", ticks: 1)))
}

private func replacingPerformance(_ note: MusicXMLNoteEvent, with performance: MusicXMLNotePerformance) -> MusicXMLNoteEvent {
    .init(sourceID: note.sourceID, performedOccurrenceIndex: note.performedOccurrenceIndex,
          partID: note.partID, measureNumber: note.measureNumber, tick: note.tick,
          durationTicks: note.durationTicks, hasExplicitDuration: note.hasExplicitDuration,
          writtenPitch: note.writtenPitch, writtenRhythm: note.writtenRhythm,
          noteheadToken: note.noteheadToken, appearance: note.appearance, sourceReference: note.sourceReference,
          performance: performance, isRest: note.isRest, isMeasureRest: note.isMeasureRest,
          isPrintObjectVisible: note.isPrintObjectVisible, isChord: note.isChord, isGrace: note.isGrace,
          isCue: note.isCue, staffTypeToken: note.staffTypeToken, ties: note.ties, slurs: note.slurs,
          tuplets: note.tuplets, stem: note.stem, beams: note.beams, staff: note.staff, voice: note.voice,
          voiceToken: note.voiceToken, articulations: note.articulations, arpeggiates: note.arpeggiates,
          performanceNotations: note.performanceNotations, fingerings: note.fingerings)
}
