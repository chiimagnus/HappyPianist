import Foundation

/// One projection of native note-on/off seconds into the full key occupation interval.
public struct PianoMechanicalContactTimeline: Equatable, Sendable {
    public struct Timing: Codable, Equatable, Sendable {
        public let attackSeconds: Double
        public let releaseSeconds: Double
        public init(attackSeconds: Double = 0.035, releaseSeconds: Double = 0.045) {
            self.attackSeconds = attackSeconds
            self.releaseSeconds = releaseSeconds
        }
        public static let r1 = Timing()
    }

    public struct Gate: Codable, Equatable, Sendable {
        public let occurrenceID: String
        public let noteOn: Double
        public let noteOff: Double
        public var attackStart: Double
        public var releaseEnd: Double
    }

    public enum InvalidInput: Error, Equatable {
        case invalidTiming
        case duplicateOccurrence
        case incompleteNativeContact(String)
        case missingRearm(String)
    }

    public let gates: [Gate]
    public let contacts: PianoKeyContactTimeline

    public init(nativeContacts: PianoKeyContactTimeline, leadInSeconds: Double,
                timing: Timing = .r1) throws {
        guard leadInSeconds.isFinite, leadInSeconds >= 0,
              timing.attackSeconds.isFinite, timing.attackSeconds > 0,
              timing.releaseSeconds.isFinite, timing.releaseSeconds > 0,
              (timing.attackSeconds + timing.releaseSeconds).isFinite else {
            throw InvalidInput.invalidTiming
        }
        guard Set(nativeContacts.contacts.map(\.occurrenceID)).count == nativeContacts.contacts.count else {
            throw InvalidInput.duplicateOccurrence
        }
        var values: [Gate] = []
        for contact in nativeContacts.contacts {
            try Task.checkCancellation()
            guard !contact.carriedIn, let on = contact.onsetSeconds, let off = contact.releaseSeconds,
                  on.isFinite, off.isFinite, on < off else {
                throw InvalidInput.incompleteNativeContact(contact.occurrenceID)
            }
            values.append(.init(occurrenceID: contact.occurrenceID, noteOn: on + leadInSeconds,
                noteOff: off + leadInSeconds, attackStart: on + leadInSeconds - timing.attackSeconds,
                releaseEnd: off + leadInSeconds + timing.releaseSeconds))
        }
        let byKey = Dictionary(grouping: nativeContacts.contacts.indices, by: { nativeContacts.contacts[$0].midiNote })
        for indices in byKey.values {
            let ordered = indices.sorted { values[$0].noteOn == values[$1].noteOn
                ? values[$0].occurrenceID < values[$1].occurrenceID : values[$0].noteOn < values[$1].noteOn }
            for (before, after) in zip(ordered, ordered.dropFirst()) {
                let gap = values[after].noteOn - values[before].noteOff
                guard gap > 0 else { throw InvalidInput.missingRearm(values[before].occurrenceID) }
                if gap < timing.attackSeconds + timing.releaseSeconds {
                    let boundary = values[before].noteOff + gap * timing.releaseSeconds
                        / (timing.attackSeconds + timing.releaseSeconds)
                    values[before].releaseEnd = min(values[before].releaseEnd, boundary)
                    values[after].attackStart = max(values[after].attackStart, boundary)
                }
            }
        }
        for gate in values {
            guard gate.attackStart.isFinite, gate.releaseEnd.isFinite, gate.attackStart >= 0,
                  gate.attackStart < gate.noteOn, gate.noteOn < gate.noteOff, gate.noteOff < gate.releaseEnd else {
                throw InvalidInput.incompleteNativeContact(gate.occurrenceID)
            }
        }
        gates = values
        contacts = .init(contacts: zip(nativeContacts.contacts, values).map { contact, gate in
            .init(occurrenceID: contact.occurrenceID, midiNote: contact.midiNote, staff: contact.staff,
                  handAssignment: contact.handAssignment, fingerings: contact.fingerings,
                  velocity: contact.velocity, guideID: contact.guideID, stepIndex: contact.stepIndex,
                  carriedIn: contact.carriedIn, timing: .scheduled(onsetSeconds: gate.attackStart,
                                                                releaseSeconds: gate.releaseEnd),
                  performance: contact.performance)
        })
    }
}
