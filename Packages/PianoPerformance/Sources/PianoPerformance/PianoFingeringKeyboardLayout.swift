import Foundation

/// The calibrated keyboard facts that fingering planning needs without importing App geometry.
public struct PianoFingeringKeyboardLayout: Equatable, Sendable {
    public enum KeyKind: String, Equatable, Sendable {
        case white
        case black
    }

    public struct Key: Equatable, Sendable {
        public let midiNote: Int
        public let kind: KeyKind
        public let localX: Double
        public let contactHalfWidth: Double
        public var minimumContactX: Double { localX - contactHalfWidth }
        public var maximumContactX: Double { localX + contactHalfWidth }
        var isValid: Bool {
            localX.isFinite && contactHalfWidth.isFinite && contactHalfWidth >= 0
                && minimumContactX.isFinite && maximumContactX.isFinite
        }

        public init(midiNote: Int, kind: KeyKind, localX: Double, contactHalfWidth: Double = 0) {
            self.midiNote = midiNote
            self.kind = kind
            self.localX = localX
            self.contactHalfWidth = contactHalfWidth
        }
    }

    public let keys: [Key]

    public init(keys: [Key]) {
        self.keys = keys.sorted {
            if $0.midiNote != $1.midiNote { return $0.midiNote < $1.midiNote }
            return $0.localX < $1.localX
        }
    }

    public var centersByMIDI: [Int: Double] {
        Dictionary(grouping: keys, by: \.midiNote).compactMapValues {
            $0.count == 1 && $0[0].isValid ? $0[0].localX : nil
        }
    }

    /// Returns nil for absent, duplicated, or non-finite calibrated keys.
    public func key(forMIDINote midiNote: Int) -> Key? {
        let matches = keys.filter { $0.midiNote == midiNote }
        guard matches.count == 1, let key = matches.first, key.isValid else { return nil }
        return key
    }

    /// Necessary X extent for one point in every declared contact footprint; not a complete hand pose.
    public static func minimumContactSpan(of keys: [Key]) -> Double? {
        guard keys.allSatisfy(\.isValid) else { return nil }
        guard let lower = keys.map(\.minimumContactX).max(),
              let upper = keys.map(\.maximumContactX).min() else { return 0 }
        return max(0, lower - upper)
    }
}
