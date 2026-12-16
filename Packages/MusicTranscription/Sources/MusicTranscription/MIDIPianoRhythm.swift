import MIDIFile
import MusicCore

/// A revisable rhythmic reading. All tick values here, except in the timeline
/// and in explicit timing anchors, are written units, never playback ticks.
public struct MIDIPianoRhythm: Sendable {
    public typealias EventID = MIDIFileDocument.Event.ID
    public static let version = 1
    /// 3840 × 21 represents the shared grid plus sevenths and ninths exactly.
    public static let ticksPerQuarter = 80_640

    public struct Configuration: Equatable, Sendable {
        public enum Timing: Sendable { case precise, expressive }

        /// Fills only the region before the first source declaration.
        public var initialMeter: ScoreMeter?
        /// The first bar's length. Zero explicitly chooses a full first bar.
        public var pickup: ScoreWrittenRhythm.Duration?
        /// For SMPTE without an initial musical tempo. Does not set the physical clock.
        public var microsecondsPerQuarter: UInt32?
        /// Confirmed source ticks for successive written quarter beats, from tick zero.
        /// A complete map replaces the inferred beat axis for this reading only.
        public var quarterAnchors: [UInt64] = []
        public var timing: Timing = .precise
        /// Explicit authorization to pair an ambiguous group by track, only
        /// when every track has exactly one possible attack and one release.
        public var confirmTrackPairs = false

        public init() {}
    }

    public enum Origin: Equatable, Sendable {
        case declared([EventID])
        case confirmed
        case inferred
    }

    public struct Measure: Equatable, Sendable {
        public let span: ScoreMeasureSpan
        public let meter: ScoreMeter
        public let meterOrigin: Origin
        public let pickup: Origin?
    }

    public struct Fragment: Equatable, Sendable {
        public let measureIndex: Int
        public let startTick: Int
        public let endTick: Int
        public let rhythm: ScoreWrittenRhythm
        public let tuplet: ScoreTuplet?
        public let tieFromPrevious: Bool
        public let tieToNext: Bool
    }

    public struct Note: Equatable, Identifiable, Sendable {
        public let id: EventID
        /// Nil when no physical key-up can be assigned with confidence.
        public let release: EventID?
        public let confirmedByTrack: Bool
        public let onsetTick: Int
        /// Empty when a duration cannot be recovered. See issues for the input IDs.
        public let fragments: [Fragment]
    }

    public enum Issue: Equatable, Sendable {
        case ambiguousPairs(attacks: [EventID], releases: [EventID])
        case unmatchedRelease(EventID)
        case missingRelease(EventID)
        case stopped(attacks: [EventID], controller: EventID)
        case zeroGate(EventID)
        case uncertainTiming(EventID)
        case possibleDetached(EventID, alternativeEnd: Int)
        case unresolvedRest(Range<Int>)
        case possibleNestedTuplet(groupID: String)
        case alternativeTuplet(attacks: [EventID], startTick: Int, endTick: Int, ratio: ScoreTimeModification)
        case paddedLastMeasure
    }

    public enum Problem: Error, Equatable, Sendable {
        case chooseMeter
        case chooseTempo
        case invalidMeter
        case unsupportedMeter
        case invalidTempo
        case invalidPickup
        case invalidAnchors
        case offGridMeter(EventID)
        case unresolvedRepetition(EventID, EventID)
        case unrepresentableRhythm
        case capacityExceeded
    }

    public let timeline: MIDIPianoTimeline
    public let configuration: Configuration
    public let measures: [Measure]
    public let notes: [Note]
    /// Gaps shared by the whole piano. Per-voice rests require voice separation.
    /// Suppressed if missing or ambiguous durations could conceal held keys.
    public let rests: [Fragment]
    public let issues: [Issue]
    let tupletGroups: [String: RhythmGrid.Group]
    let uncertainOccupancy: [Range<Int>]

    public static func infer(from timeline: MIDIPianoTimeline,
                             configuration: Configuration = .init()) throws -> Self {
        try Task.checkCancellation()
        let keys = try PianoKeys(timeline: timeline, confirmTrackPairs: configuration.confirmTrackPairs)
        let clock = try RhythmClock(timeline: timeline, configuration: configuration, end: keys.end)
        let bars = try WrittenBars(timeline: timeline, keys: keys, clock: clock, configuration: configuration)
        return try RhythmWriter.write(timeline: timeline, keys: keys, clock: clock,
                                      bars: bars, configuration: configuration)
    }
}
