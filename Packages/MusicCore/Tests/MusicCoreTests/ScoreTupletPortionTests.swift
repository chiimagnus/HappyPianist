import MusicCore
import Testing

@Suite struct ScoreTupletPortionTests {
    @Test func typedValueEditsSynchronizePresenceWithoutChangingOtherFacts() {
        for number in [Int.min, -1, 0, 1, 7, Int.max] {
            var portion = ScoreTupletPortion()
            portion.number = number
            #expect(portion == ScoreTupletPortion(number: number))
            var copy = portion
            copy.number = nil
            #expect(copy == ScoreTupletPortion())
            #expect(portion.number == number && portion.hasNumber)
        }
        for type in ScoreNoteType.allCases {
            var portion = ScoreTupletPortion()
            portion.noteType = type
            #expect(portion == ScoreTupletPortion(noteType: type))
            var copy = portion
            copy.noteType = nil
            #expect(copy == ScoreTupletPortion())
            #expect(portion.noteType == type && portion.hasType)
        }
    }

    @Test func explicitInitializerPresenceStillOverridesValueInference() {
        for present in [false, true] {
            let portion = ScoreTupletPortion(number: 7, hasNumber: present,
                noteType: .eighth, hasType: present)
            #expect(portion.number == 7 && portion.noteType == .eighth)
            #expect(portion.hasNumber == present && portion.hasType == present)
            let unsupported = ScoreTupletPortion(hasNumber: present, hasType: present)
            #expect(unsupported.number == nil && unsupported.noteType == nil)
            #expect(unsupported.hasNumber == present && unsupported.hasType == present)
        }
        let inferred = ScoreTupletPortion(number: 7, noteType: .eighth)
        #expect(inferred.hasNumber && inferred.hasType)
        var clearedUnsupported = ScoreTupletPortion(hasNumber: true, hasType: true)
        clearedUnsupported.number = nil
        clearedUnsupported.noteType = nil
        #expect(clearedUnsupported == ScoreTupletPortion())
    }

    @Test func explicitFlagsAndLaterTypedEditsHaveDeliberateLastWriteSemantics() {
        let style = ScoreWrittenStyle(color: 0xFF123456)
        var portion = ScoreTupletPortion(number: 7, hasNumber: false,
            noteType: .eighth, hasType: false, dotCount: 1,
            numberStyle: style, typeStyle: style)
        portion.number = 7
        portion.noteType = .eighth
        #expect(portion.hasNumber && portion.hasType)
        portion.hasNumber = false
        portion.hasType = false
        #expect(portion.number == 7 && portion.noteType == .eighth)
        #expect(!portion.hasNumber && !portion.hasType)
        portion.number = nil
        portion.noteType = nil
        #expect(!portion.hasNumber && !portion.hasType)
        portion.hasNumber = true
        portion.hasType = true
        #expect(portion.number == nil && portion.noteType == nil)
        #expect(portion.hasNumber && portion.hasType)
        #expect(portion.numberStyle == style && portion.typeStyle == style)
        #expect(portion.dotCount == 1)
    }
}
