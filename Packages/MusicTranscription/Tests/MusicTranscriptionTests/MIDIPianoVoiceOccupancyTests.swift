import MusicTranscription
import Testing

struct MIDIPianoVoiceOccupancyTests {
    @Test(arguments: [false, true])
    func suspendedVoiceDoesNotAddRestsToAnEntirelyInactiveMeasure(otherVoice: Bool) throws {
        let quarter = MIDIPianoRhythm.ticksPerQuarter
        var events = [meter()] + note(72, 0, 480) + note(74, 4080, 4320)
        if otherVoice { events += note(40, 1680, 4080) }
        let rhythm = try MIDIPianoRhythm.infer(from: piano([events], end: 5760))
        let reading = try MIDIPianoVoices.infer(from: rhythm)
        let upper = reading.notes.filter { $0.staff == .upper }
        try #require(upper.count == 2)
        let voice = try #require(upper.first?.voice)
        #expect(upper.last?.voice == voice)
        #expect(reading.rests.filter { $0.voice == voice }.map(\.fragment.measureIndex) == [0, 2, 2])
        let innerBar = 4 * quarter..<8 * quarter
        let commonSilence = rhythm.rests.filter { $0.measureIndex == 1 }
        if otherVoice {
            #expect(commonSilence.isEmpty)
            #expect(rhythm.notes[1].fragments.contains { ($0.startTick..<$0.endTick) == innerBar })
        } else {
            #expect(commonSilence.first?.startTick == innerBar.lowerBound)
            #expect(commonSilence.last?.endTick == innerBar.upperBound)
            #expect(commonSilence.reduce(0) { $0 + $1.endTick - $1.startTick } == innerBar.count)
        }
    }

    @Test(arguments: [false, true])
    func uncertainOccupancyOnlySuppressesLocalVoiceRests(stopped: Bool) throws {
        let quarter = MIDIPianoRhythm.ticksPerQuarter
        let known = [meter()] + note(72, 0, 480) + note(74, 1920, 2160) + note(76, 3840, 4320)
        var uncertain: [Point] = [(1920, [145, 45, 80])]
        if stopped { uncertain.append((2400, [177, 123, 0])) }
        let timeline = try piano([known + uncertain], end: 5760)
        let rhythm = try MIDIPianoRhythm.infer(from: timeline)
        let reading = try MIDIPianoVoices.infer(from: rhythm)
        try #require(reading.notes.count == 4)
        let voice = try #require(reading.notes[0].voice)
        #expect(reading.notes[2].voice == nil)
        #expect(reading.rhythm.notes == rhythm.notes)
        #expect(reading.rhythm.timeline.source.bytes == timeline.source.bytes)
        #expect(reading.rests.contains {
            $0.voice == voice && $0.fragment.startTick == quarter && $0.fragment.endTick == 4 * quarter
        })
        let blocking = 4 * quarter..<(stopped ? 5 : 12) * quarter
        #expect(!reading.rests.contains { ($0.fragment.startTick..<$0.fragment.endTick).overlaps(blocking) })
        #expect(reading.unresolvedRests.contains { $0.voice == voice && $0.interval.lowerBound == 9 * quarter / 2 })
        #expect(reading.rests.contains { $0.fragment.startTick == 5 * quarter } == stopped)
        #expect(reading.rests.contains { $0.fragment.startTick == 9 * quarter } == stopped)
    }
}
