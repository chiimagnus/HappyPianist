import Foundation

/// The contents of one Standard MIDI File, before track selection or note pairing.
public struct MIDIFileDocument: Sendable {
    public enum Format: UInt16, Sendable {
        case singleTrack = 0
        case simultaneousTracks = 1
        case independentSequences = 2
    }

    public enum Division: Equatable, Sendable {
        case ticksPerQuarter(UInt16)
        case smpte(rate: FrameRate, ticksPerFrame: UInt8)
    }

    public enum FrameRate: Int8, CaseIterable, Sendable {
        case fps24 = -24
        case fps25 = -25
        case dropFrame = -29
        case fps30 = -30

        /// Exact playback rate. The -29 code means 30 drop-frame.
        public var framesPerSecond: (numerator: UInt64, denominator: UInt64) {
            self == .dropFrame ? (30_000, 1_001) : (UInt64(-rawValue), 1)
        }
    }

    public struct Event: Equatable, Identifiable, Sendable {
        /// Scoped to the source bytes. A different file may have the same ordinals.
        public struct ID: Hashable, Sendable {
            public let track: Int
            public let index: Int
        }

        public let id: ID
        public let deltaTicks: UInt32
        public let tick: UInt64
        /// Includes the delta VLQ and exactly the status/data bytes present on disk.
        public let byteRange: Range<Int>
        public let message: Message
    }

    public enum Message: Equatable, Sendable {
        case channel(ChannelMessage)
        case trackName(Data)
        case instrumentName(Data)
        case tempo(microsecondsPerQuarter: UInt32)
        case timeSignature(numerator: UInt8, denominatorPower: UInt8, clocksPerClick: UInt8, thirtySecondsPerQuarter: UInt8)
        case keySignature(fifths: Int8, minor: Bool)
        case endOfTrack
        /// All other meta events, including unknown types and undecoded text.
        case meta(type: UInt8, data: Data)
        /// A single F0 or F7 packet, including standalone F7 escape events.
        case systemExclusive(status: UInt8, data: Data)
    }

    public struct ChannelMessage: Equatable, Sendable {
        public enum Kind: UInt8, Sendable {
            case noteOff = 0x80
            case noteOn = 0x90
            case polyphonicPressure = 0xA0
            case controlChange = 0xB0
            case programChange = 0xC0
            case channelPressure = 0xD0
            case pitchBend = 0xE0
        }

        public let kind: Kind
        /// Zero-based wire channel.
        public let channel: UInt8
        public let data1: UInt8
        public let data2: UInt8?

        /// Supply data2 for every kind except Program Change and Channel Pressure.
        /// The encoder validates the channel, data widths and message length.
        public init(kind: Kind, channel: UInt8, data1: UInt8, data2: UInt8? = nil) {
            self.kind = kind
            self.channel = channel
            self.data1 = data1
            self.data2 = data2
        }

        public var status: UInt8 { kind.rawValue | channel }
        public var isNoteRelease: Bool { kind == .noteOff || (kind == .noteOn && data2 == 0) }
    }

    public let bytes: Data
    public let format: Format
    public let division: Division
    /// File order. Each track has its own clock origin, running status and event order.
    public let tracks: [[Event]]
}
