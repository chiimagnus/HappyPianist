import MIDIFile
import MusicCore

public struct MIDIPianoVoices: Sendable {
    public typealias StreamID = MIDIPianoSelection.Stream.ID
    public typealias EventID = MIDIPianoRhythm.EventID
    public static let version = 1

    public enum Staff: Int, Sendable { case upper = 1, lower }
    public enum StaffEvidence: Sendable { case confirmed, staffLabel, separatedStreams, context }

    public struct Correction: Equatable, Sendable {
        public var staff: Staff?
        public var voice: Int?
        public var pitch: ScoreWrittenPitch?

        public init(staff: Staff? = nil, voice: Int? = nil, pitch: ScoreWrittenPitch? = nil) {
            self.staff = staff
            self.voice = voice
            self.pitch = pitch
        }
    }

    public struct Configuration: Equatable, Sendable {
        public var staves: [StreamID: Staff] = [:]
        public var corrections: [EventID: Correction] = [:]
        public init() {}
    }

    public struct Note: Identifiable, Equatable, Sendable {
        public let id: EventID
        public let stream: StreamID
        public let staff: Staff
        public let staffEvidence: StaffEvidence
        public let voice: Int?
        public let voiceConfirmed: Bool
        public let pitch: ScoreWrittenPitch
        public let pitchConfirmed: Bool
        public let alternativePitch: ScoreWrittenPitch?
        public let keyChangeIndex: Int?
    }

    public struct Rest: Equatable, Sendable {
        public let voice: Int
        public let staff: Staff
        public let fragment: MIDIPianoRhythm.Fragment
    }

    public struct Gap: Equatable, Sendable {
        public let voice: Int
        public let interval: Range<Int>
    }

    public enum Problem: Error, Equatable, Sendable {
        case unknownStream
        case unknownAttack
        case invalidPitch(EventID)
        case invalidVoice(EventID)
        case voiceConflict(EventID, EventID)
        case voiceLimit(EventID)
    }

    public let rhythm: MIDIPianoRhythm
    public let configuration: Configuration
    public let notes: [Note]
    public let rests: [Rest]
    public let unresolvedRests: [Gap]

    public static func infer(from rhythm: MIDIPianoRhythm, configuration: Configuration = .init()) throws -> Self {
        try Task.checkCancellation()
        let attacks = try attacks(from: rhythm, configuration: configuration)
        let order = try attacks.indices.sorted { left, right in
            try Task.checkCancellation()
            let earlier = attacks[left]
            let later = attacks[right]
            return (earlier.start, earlier.correction?.voice == nil ? 1 : 0, -earlier.key, left)
                < (later.start, later.correction?.voice == nil ? 1 : 0, -later.key, right)
        }
        let placements = try place(attacks, order: order, timeline: rhythm.timeline, configuration: configuration)
        let voices = try separate(attacks, order: order, placements: placements, rhythm: rhythm)
        var notes: [Note] = []
        for (index, attack) in attacks.enumerated() {
            try Task.checkCancellation()
            let choice = try spell(attack, timeline: rhythm.timeline)
            notes.append(.init(id: attack.id, stream: attack.stream, staff: placements[index].staff,
                               staffEvidence: placements[index].evidence, voice: voices[index],
                               voiceConfirmed: attack.correction?.voice != nil, pitch: choice.pitch,
                               pitchConfirmed: attack.correction?.pitch != nil, alternativePitch: choice.other,
                               keyChangeIndex: attack.change))
        }
        let silence = try RhythmWriter.voiceRests(rhythm: rhythm, notes: notes, order: order)
        return Self(rhythm: rhythm, configuration: configuration, notes: notes,
                    rests: silence.rests, unresolvedRests: silence.gaps)
    }

    struct Attack {
        let id: EventID
        let stream: StreamID
        let key: Int
        let start: Int
        let end: Int?
        let change: Int?
        let correction: Correction?
    }

    private static func attacks(from rhythm: MIDIPianoRhythm, configuration: Configuration) throws -> [Attack] {
        let timeline = rhythm.timeline
        var cursor = 0
        var keyChange: Int?
        var confirmed = 0
        var streams = Set(configuration.staves.keys)
        var attacks: [Attack] = []
        for note in rhythm.notes {
            try Task.checkCancellation()
            let event = timeline.source.tracks[note.id.track][note.id.index]
            guard case let .channel(message) = event.message,
                  let stream = timeline.channels[note.id.track][note.id.index] else { throw Problem.unknownAttack }
            streams.remove(stream)
            while cursor < timeline.changes.count, timeline.changes[cursor].tick <= event.tick {
                try Task.checkCancellation()
                if case .key = timeline.changes[cursor].value { keyChange = cursor }
                cursor += 1
            }
            let correction = configuration.corrections[note.id]
            if correction != nil { confirmed += 1 }
            attacks.append(.init(id: note.id, stream: stream, key: Int(message.data1), start: note.onsetTick,
                                 end: note.fragments.last?.endTick, change: keyChange, correction: correction))
        }
        guard confirmed == configuration.corrections.count else { throw Problem.unknownAttack }
        guard streams.isEmpty else { throw Problem.unknownStream }
        return attacks
    }
}
