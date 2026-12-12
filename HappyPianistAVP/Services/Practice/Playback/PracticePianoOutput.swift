import Practice

/// Keys are mechanical: a note-off lifts the key even if the pedal keeps it sounding.
/// Only delivered output enters this projection, never a target, finger observation or proposed note.
struct PracticePianoOutput: Equatable {
    private(set) var notes = Set<Int>()
    private(set) var sustain = false

    /// Each player releases only its own keys. Never feed the union back to the user input stream.
    func merging(_ other: Self) -> Self {
        Self(notes: notes.union(other.notes), sustain: sustain || other.sustain)
    }

    mutating func apply(_ event: PracticeSequencerMIDIEvent.Kind) {
        switch event {
        case let .noteOn(midi, velocity) where velocity > 0: notes.insert(midi)
        case let .noteOff(midi), let .noteOn(midi, _): notes.remove(midi)
        case let .controlChange(64, value): sustain = value >= 64
        case .controlChange(120, _), .controlChange(123, _): notes.removeAll()
        case .controlChange(121, _): sustain = false
        default: break
        }
    }
}

/// Sample only the ordered output events of the loaded MIDI sequence at its audio clock.
struct PracticePianoSequence {
    private let events: [PracticeSequencerMIDIEvent]
    private var next = 0
    private(set) var output = PracticePianoOutput()

    init(_ events: [PracticeSequencerMIDIEvent] = []) {
        self.events = events
    }

    mutating func advance(to seconds: Double) {
        guard seconds.isFinite else { return }
        if next > 0 && events[next - 1].timeSeconds > seconds {
            next = 0
            output = .init()
        }
        while next < events.count, events[next].timeSeconds <= seconds {
            output.apply(events[next].kind)
            next += 1
        }
    }
}

extension PracticeSessionViewModel {
    var pianoOutput: PracticePianoOutput {
        if isManualReplayPlaying { return manualReplayService?.piano.output ?? .init() }
        if autoplayState == .playing { return playbackControlService?.piano.output ?? .init() }
        return virtualPianoInputController?.liveOutput ?? .init()
    }
}
