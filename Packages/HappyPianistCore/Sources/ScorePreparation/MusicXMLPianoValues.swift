import MusicXML

/// Piano playback choices applied after the SDK preserves the source's native values.
enum MusicXMLPianoValues {
    static func midiNote(_ pitch: MusicXMLPitch) -> Int? {
        let roundedAlter = pitch.alter.rounded()
        guard roundedAlter.isFinite, abs(pitch.alter - roundedAlter) < 0.000_001,
              let alteration = Int(exactly: roundedAlter), let step = pitch.playbackStep else { return nil }
        let base: Int = switch step {
        case .c: 0; case .d: 2; case .e: 4; case .f: 5; case .g: 7; case .a: 9; case .b: 11
        }
        let (octave, octaveOverflow) = pitch.octave.addingReportingOverflow(1)
        let (octaveSemitones, multiplyOverflow) = octave.multipliedReportingOverflow(by: 12)
        let (natural, naturalOverflow) = octaveSemitones.addingReportingOverflow(base)
        let (value, alterationOverflow) = natural.addingReportingOverflow(alteration)
        guard !octaveOverflow, !multiplyOverflow, !naturalOverflow, !alterationOverflow,
              (0...127).contains(value) else { return nil }
        return value
    }

    static func velocity(_ scalar: MusicXMLScalar?) -> UInt8? {
        guard let percent = scalar?.value, percent.isFinite else { return nil }
        let value = (percent * 90 / 100).rounded(.toNearestOrAwayFromZero)
        return UInt8(min(127, max(0, value)))
    }

    static func velocity(_ value: MusicXMLDynamicValue) -> UInt8? {
        switch value {
        case let .sound(value): velocity(value)
        case let .mark(mark):
            switch mark {
            case .ppp: 30; case .pp: 40; case .p: 50; case .mp: 60; case .mf: 75
            case .f: 90; case .ff: 105; case .fff: 115; case .ffff: 120
            }
        }
    }

    static func graceFraction(_ scalar: MusicXMLScalar?) -> Double? {
        guard let value = scalar?.value, value.isFinite else { return nil }
        let normalized = value > 1 ? value / 100.0 : value
        let clamped = min(1, max(0, normalized))
        return clamped == 0 ? nil : clamped
    }

}

extension MusicXMLNoteEvent {
    var pianoMIDINote: Int? { writtenPitch.flatMap(MusicXMLPianoValues.midiNote) }
    var pianoDynamicsVelocity: UInt8? { MusicXMLPianoValues.velocity(performance.dynamics) }
    var pianoGraceStealPrevious: Double? { MusicXMLPianoValues.graceFraction(performance.grace?.stealTimePrevious) }
    var pianoGraceStealFollowing: Double? { MusicXMLPianoValues.graceFraction(performance.grace?.stealTimeFollowing) }
    var pianoGraceMakeTimeTicks: Int? {
        performance.grace?.makeTime?.ticks.flatMap { $0 > 0 ? $0 : nil }
    }
}

extension MusicXMLDynamicEvent {
    var pianoVelocity: UInt8? { MusicXMLPianoValues.velocity(value) }
}
