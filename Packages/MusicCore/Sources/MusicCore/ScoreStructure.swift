import Foundation

public struct ScoreEventScope: Equatable, Sendable {
    public let partID: String
    public let staff: Int?
    public let voice: Int?

    public init(
        partID: String,
        staff: Int?,
        voice: Int?
    ) {
        self.partID = partID
        self.staff = staff
        self.voice = voice
    }
}

public struct ScoreTimeSignatureEvent: Equatable, Identifiable, Sendable {
    public var id: String {
        "\(tick)-\(meter.displayText)-\(scope.partID)"
    }

    public let tick: Int
    public let meter: ScoreMeter
    public let scope: ScoreEventScope

    public var beats: Int {
        meter.totalBeats
    }

    public var beatType: Int {
        meter.primaryBeatType
    }

    public let sourceLocation: ScoreSourceLocation?

    public init(tick: Int, meter: ScoreMeter, scope: ScoreEventScope, sourceLocation: ScoreSourceLocation? = nil) {
        self.tick = tick
        self.meter = meter
        self.scope = scope
        self.sourceLocation = sourceLocation
    }

    public init(tick: Int, beats: Int, beatType: Int, scope: ScoreEventScope) {
        self.init(
            tick: tick,
            meter: ScoreMeter(
                components: [.init(beatGroups: [beats], beatType: beatType)],
                symbol: nil,
                isSenzaMisura: false,
                approximation: nil
            ),
            scope: scope
        )
    }
}

public struct ScoreKeySignatureEvent: Equatable, Identifiable, Sendable {
    public var id: String {
        let key = fifths.map { String($0) } ?? signature.alterations.map {
            "\($0.step):\($0.alter):\($0.accidentalToken ?? ""):\($0.smuflName ?? "")"
        }.joined(separator: ",")
        return "\(tick)-\(key)-\(modeToken ?? "")-\(scope.partID)-\(scope.staff.map { String($0) } ?? "*")"
    }

    public let tick: Int
    public let signature: ScoreKeySignature
    public let cancellation: ScoreKeyCancellation?
    public let scope: ScoreEventScope
    public var fifths: Int? { signature.fifths }
    public var modeToken: String? { signature.modeToken }

    public let sourceLocation: ScoreSourceLocation?

    public init(tick: Int, signature: ScoreKeySignature, cancellation: ScoreKeyCancellation? = nil,
                scope: ScoreEventScope, sourceLocation: ScoreSourceLocation? = nil) {
        self.tick = tick
        self.signature = signature
        self.cancellation = cancellation
        self.scope = scope
        self.sourceLocation = sourceLocation
    }

    public init(tick: Int, fifths: Int, modeToken: String?, scope: ScoreEventScope) {
        self.init(tick: tick, signature: .init(fifths: fifths, modeToken: modeToken), scope: scope)
    }
}

/// Written clef state and its source appearance, independent of sounding pitch.
public struct ScoreClef: Equatable, Sendable {
    public let signToken: String?
    public let line: Int?
    public let octaveChange: Int?
    public let numberToken: String?
    public let style: ScoreWrittenStyle
    public let isAdditional: Bool
    public let isPrintObjectVisible: Bool
    public let isAfterBarline: Bool
    public let editorial: ScoreEditorial?

    public init(
        signToken: String?,
        line: Int?,
        octaveChange: Int?,
        numberToken: String?,
        style: ScoreWrittenStyle = .init(),
        isAdditional: Bool = false,
        isPrintObjectVisible: Bool = true,
        isAfterBarline: Bool = false,
        editorial: ScoreEditorial? = nil
    ) {
        self.editorial = editorial
        self.signToken = signToken
        self.line = line
        self.octaveChange = octaveChange
        self.numberToken = numberToken
        self.style = style
        self.isAdditional = isAdditional
        self.isPrintObjectVisible = isPrintObjectVisible
        self.isAfterBarline = isAfterBarline
    }
}

public struct ScoreClefEvent: Equatable, Identifiable, Sendable {
    public var id: String {
        "\(tick)-\(signToken ?? "")-\(line ?? -1)-\(octaveChange ?? 0)-\(numberToken ?? "")-\(scope.partID)"
    }

    public let tick: Int
    public let clef: ScoreClef
    public let scope: ScoreEventScope
    public var signToken: String? { clef.signToken }
    public var line: Int? { clef.line }
    public var octaveChange: Int? { clef.octaveChange }
    public var numberToken: String? { clef.numberToken }

    public let sourceLocation: ScoreSourceLocation?

    public init(tick: Int, clef: ScoreClef, scope: ScoreEventScope, sourceLocation: ScoreSourceLocation? = nil) {
        self.tick = tick
        self.clef = clef
        self.scope = scope
        self.sourceLocation = sourceLocation
    }

    public init(
        tick: Int,
        signToken: String?,
        line: Int?,
        octaveChange: Int?,
        numberToken: String?,
        scope: ScoreEventScope,
        style: ScoreWrittenStyle = .init(),
        isAdditional: Bool = false,
        isPrintObjectVisible: Bool = true,
        isAfterBarline: Bool = false,
        editorial: ScoreEditorial? = nil
    ) {
        self.init(tick: tick, clef: .init(signToken: signToken, line: line, octaveChange: octaveChange,
            numberToken: numberToken, style: style, isAdditional: isAdditional,
            isPrintObjectVisible: isPrintObjectVisible, isAfterBarline: isAfterBarline, editorial: editorial), scope: scope)
    }
}

public struct ScoreMeasureSpan: Equatable, Identifiable, Sendable {
    /// Exact signed subtraction of source ticks, including the native Int edges.
    /// This is a measure-local coordinate, not a rewritten score tick.
    public struct Offset: Hashable, Comparable, Sendable {
        private let negative: Bool
        private let magnitude: UInt

        public init(tick: Int, relativeTo start: Int) {
            negative = tick < start
            magnitude = negative
                ? UInt(bitPattern: start) &- UInt(bitPattern: tick)
                : UInt(bitPattern: tick) &- UInt(bitPattern: start)
        }

        public var ticks: Double { (negative ? -1 : 1) * Double(magnitude) }

        public static func < (a: Self, b: Self) -> Bool {
            if a.negative != b.negative { return a.negative }
            return a.negative ? a.magnitude > b.magnitude : a.magnitude < b.magnitude
        }
    }

    public struct Position: Hashable, Comparable, Sendable {
        public let occurrenceIndex: Int
        public let offset: Offset

        public static func < (a: Self, b: Self) -> Bool {
            a.occurrenceIndex != b.occurrenceIndex
                ? a.occurrenceIndex < b.occurrenceIndex : a.offset < b.offset
        }
    }

    public func position(atTick tick: Int) -> Position {
        .init(occurrenceIndex: occurrenceIndex, offset: .init(tick: tick, relativeTo: startTick))
    }

    public var id: String {
        "\(partID)-\(sourceMeasureIndex)-\(occurrenceIndex)-\(startTick)-\(endTick)"
    }

    public let partID: String
    public let measureNumber: Int
    public let sourceMeasureIndex: Int
    public let sourceMeasureNumberToken: String?
    public let occurrenceIndex: Int
    public let repeatPass: Int?
    public let startTick: Int
    public let endTick: Int

    public var sourceMeasureID: ScoreSourceMeasureID {
        ScoreSourceMeasureID(
            partID: partID,
            sourceMeasureIndex: sourceMeasureIndex,
            sourceNumberToken: sourceMeasureNumberToken
        )
    }

    public var occurrenceID: ScoreMeasureOccurrenceID {
        ScoreMeasureOccurrenceID(
            sourceMeasureID: sourceMeasureID,
            occurrenceIndex: occurrenceIndex
        )
    }

    public init(
        partID: String,
        measureNumber: Int,
        sourceMeasureIndex: Int,
        sourceMeasureNumberToken: String?,
        occurrenceIndex: Int,
        startTick: Int,
        endTick: Int,
        repeatPass: Int? = nil
    ) {
        self.partID = partID
        self.measureNumber = measureNumber
        self.sourceMeasureIndex = sourceMeasureIndex
        self.sourceMeasureNumberToken = sourceMeasureNumberToken
        self.occurrenceIndex = occurrenceIndex
        self.repeatPass = repeatPass
        self.startTick = startTick
        self.endTick = endTick
    }
}
