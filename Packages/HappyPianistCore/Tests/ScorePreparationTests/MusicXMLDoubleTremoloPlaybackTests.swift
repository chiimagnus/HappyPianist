import Foundation
import MusicCore
import MusicXML
import ScorePerformance
@testable import ScorePreparation
import Testing

private let divisions = ScoreTimebase.ticksPerQuarter
private let attributes = """
<attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
"""

private func note(_ step: String, _ role: String?, staff: Int = 1, chord: Bool = false,
                  marks: Int = 3, voice: Int = 1, hidden: Bool = false,
                  timing: String = "", slur: String? = nil) -> String {
    let mark = role.map { "<ornaments><tremolo type=\"\($0)\">\(marks)</tremolo></ornaments>" } ?? ""
    let connection = slur.map { "<slur type=\"\($0)\"/>" } ?? ""
    let alter = step == "F" ? "<alter>1</alter>" : ""
    let finger = (staff == 1 ? 1 : 3) + (chord ? 1 : 0)
    return """
    <note dynamics="\(30 + 15 * finger)"\(timing)\(hidden ? " print-object=\"no\"" : "")>
    \(chord ? "<chord/>" : "")<pitch><step>\(step)</step>\(alter)<octave>4</octave></pitch>
    <duration>1</duration><voice>\(voice)</voice><type>half</type>
    <time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>
    <staff>\(staff)</staff><notations>\(mark)\(connection)<technical><fingering>\(finger)</fingering></technical></notations></note>
    """
}

private func score(_ measures: [String], timewise: Bool = false) -> String {
    let kind = timewise ? "score-timewise" : "score-partwise"
    let body = measures.enumerated().map { i, measure in
        let part = timewise ? "<part id=\"P1\">\(measure)</part>" : measure
        return "<measure number=\"\(i + 1)\">\(part)</measure>"
    }.joined()
    return """
    <\(kind) version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    \(timewise ? body : "<part id=\"P1\">\(body)</part>")</\(kind)>
    """
}

private func prepare(_ xml: String, name: String, r1: Bool = true) async throws -> PreparedScorePerformance {
    let source = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8))
    let song = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let input = try await ScorePreparationService().preparePerformanceSource(
        songID: song, parsedScore: source, options: r1 ? .r1ReferencePlayback : .referencePlayback)
    var hands = [ScoreSourceNoteID: ScoreHandAssignment]()
    for member in source.notes {
        let id = try #require(member.sourceID)
        hands[MusicXMLCoreMapping.noteID(id)] = .init(hand: member.staff == 1 ? .right : .left, provenance: .user)
    }
    let prepared = try input.preparePerformance(handAssignments: hands)
    if let folder = ProcessInfo.processInfo.environment["PIANO_TREMOLO_PLAYBACK_EVIDENCE"] {
        let file = URL(fileURLWithPath: folder).appendingPathComponent(name)
        try Data(xml.utf8).write(to: file.appendingPathExtension("musicxml"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(prepared.performancePlan).write(to: file.appendingPathExtension("json"))
    }
    return try prepared.project(performancePlan: prepared.performancePlan)
}

private enum Pair: String, CaseIterable {
    case same, cross, unison, hidden, roots, members, all, unequal

    var chord: Bool { [.roots, .members, .all, .unequal].contains(self) }
    var startPitches: [Int] { chord ? [60, 64] : [64] }
    var stopPitches: [Int] { self == .unison ? [64] : chord && self != .unequal ? [62, 66] : [66] }

    func xml(timewise: Bool, marked: Bool) -> String {
        let end = self == .same ? 1 : 2
        let roots = marked && self != .members
        let members = marked && [.all, .members].contains(self)
        var body = "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + attributes
        body += "<sound tempo=\"90\" damper-pedal=\"yes\"/>"
        body += note("E", roots ? "start" : nil, hidden: self == .hidden)
        if chord { body += note("C", members ? "start" : nil, chord: true) }
        body += note(self == .unison ? "E" : "F", roots ? "stop" : nil, staff: end)
        if stopPitches.count == 2 { body += note("D", members ? "stop" : nil, staff: end, chord: true) }
        body += "<sound damper-pedal=\"no\"/><barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        return score([body], timewise: timewise)
    }
}

@Test(arguments: Pair.allCases, [false, true])
private func doubleTremoloPlaybackFollowsEachSoundingMember(pair: Pair, timewise: Bool) async throws {
    for r1 in [false, true] {
        try await checkPlayback(pair: pair, timewise: timewise, r1: r1)
    }
}

private func checkPlayback(pair: Pair, timewise: Bool, r1: Bool) async throws {
    let name = "\(pair.rawValue)-\(timewise ? "timewise" : "partwise")-\(r1 ? "r1" : "generic")"
    let prepared = try await prepare(pair.xml(timewise: timewise, marked: true), name: name, r1: r1)
    let plan = prepared.performancePlan
    let plain = try await prepare(pair.xml(timewise: timewise, marked: false), name: name + "-plain", r1: r1).performancePlan
    #expect(plan.order.applied == .performed)
    #expect(prepared.writtenNotationProjection.doubleTremoloPairing.spans.count == 1)
    #expect(prepared.notationProjection.doubleTremoloPairing.occurrences.count == 2)
    #expect(!plan.controllerEvents.isEmpty && plan.controllerEvents == plain.controllerEvents)
    #expect(!plan.tempoEvents.isEmpty && plan.tempoEvents == plain.tempoEvents)
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    #expect(!plan.approximations.contains { $0.reason.contains("tremolo") })
    let width = pair.startPitches.count + pair.stopPitches.count
    try #require(plain.noteEvents.count == width * 2)
    try #require(plan.noteEvents.count == width * 16)
    #expect(Set(plan.noteEvents.map(\.id)).count == plan.noteEvents.count)
    let strokes = plan.physicalKeyPlan?.strokes ?? []
    #expect(strokes.count == (r1 ? plan.noteEvents.count : 0))
    for pass in 0..<2 {
        let base = pass * 2 * divisions
        let sources = plain.noteEvents.filter { $0.performedOnTick >= base && $0.performedOnTick < base + 2 * divisions }
        try #require(sources.count == width)
        for source in sources {
            let visit = try #require(prepared.notationProjection.performedOccurrences.first {
                $0.id == source.performedNoteID
            })
            #expect(visit.handAssignment == source.handAssignment)
            let contributed = plan.noteEvents.filter { $0.contributingPerformedNoteIDs.contains(visit.id) }
            #expect(contributed.count == width * 8)
            let attacks = contributed.filter { $0.performedNoteID == visit.id }
            #expect(visit.performanceEventIDs == attacks.map(\.id))
            #expect(attacks.count == 8)
        }
        for ordinal in 0..<16 {
            let first = ordinal.isMultiple(of: 2)
            let tick = base + ordinal * (divisions / 8)
            let group = plan.noteEvents.filter { $0.performedOnTick == tick }
            #expect(group.map(\.midiNote).sorted() == (first ? pair.startPitches : pair.stopPitches))
            for event in group {
                let owner = try #require(sources.first {
                    $0.performedOnTick == base + (first ? 0 : divisions) && $0.midiNote == event.midiNote
                })
                #expect(event.purpose == .tremolo)
                if r1 && pair == .unison && tick + divisions / 8 < 4 * divisions {
                    #expect(event.performedOffTick > tick && event.performedOffTick < tick + divisions / 8)
                } else {
                    #expect(event.performedOffTick == tick + divisions / 8)
                }
                #expect(event.id == .init(performedNoteID: owner.performedNoteID, generatedOrdinal: ordinal / 2))
                #expect(event.sourceNoteID == owner.sourceNoteID && event.performedNoteID == owner.performedNoteID)
                #expect(event.writtenPitch == owner.writtenPitch && event.staff == owner.staff)
                let marked = try #require(prepared.scoreContext.preparedScore.notes.first {
                    $0.performedID.map(MusicXMLCoreMapping.noteOccurrence) == owner.performedNoteID
                })
                #expect(event.handAssignment == owner.handAssignment)
                #expect(event.fingerings == marked.soundingFingerings.map(MusicXMLCoreMapping.fingering))
                #expect(event.fingerings.map(\.text) == owner.fingerings.map(\.text))
                #expect(event.velocityResolution == owner.velocityResolution)
                #expect(Set(event.contributingSourceNoteIDs) == Set(sources.map(\.sourceNoteID)))
                #expect(Set(event.contributingPerformedNoteIDs) == Set(sources.map(\.performedNoteID)))
                guard r1 else { continue }
                let key = try #require(strokes.first { $0.id == event.id })
                #expect(key.midiNote == event.midiNote && key.velocity == owner.velocity)
                #expect(key.handAssignment == owner.handAssignment && key.onTick == tick)
            }
        }
    }
}

@Test(arguments: [false, true])
func doubleTremoloPlaybackOnlyConsumesAdjacentVisits(timewise: Bool) async throws {
    // Only the second visit to measure 1 reaches the written stop in measure 2.
    let start = attributes.replacingOccurrences(of: "<beats>2", with: "<beats>1") + note("E", "start")
    let bar = "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    let xml = score([start + bar, note("F", "stop", staff: 2)], timewise: timewise)
    let result = try await prepare(xml, name: "boundary-\(timewise)")
    let events = result.performancePlan.noteEvents
    let spans = result.notationProjection.doubleTremoloPairing
    let pair = try #require(spans.occurrences.first)
    #expect(spans.occurrences.count == 1 && spans.unpairedChordOccurrences.count == 1)
    #expect(events.first?.purpose == .source && events.first?.performedNoteID == spans.unpairedChordOccurrences.first)
    try #require(events.count == 17)
    for (i, event) in events.dropFirst().enumerated() {
        #expect(event.purpose == .tremolo && event.performedOnTick == divisions + i * (divisions / 8))
        #expect(event.performedNoteID == (i.isMultiple(of: 2) ? pair.startChordID : pair.stopChordID))
        #expect(Set(event.contributingPerformedNoteIDs) == [pair.startChordID, pair.stopChordID])
    }
}

@Test func doubleTremoloPlaybackRejectsConflictsWithoutReplacingSources() throws {
    let start = note("E", "start"), stop = note("F", "stop")
    let reference = "<notations><level reference=\"yes\">Original</level>"
    let cases = [
        start, stop, start + note("F", "stop", voice: 2), start + note("F", "stop", marks: 2),
        start + note("D", nil) + stop, start + "<forward><duration>1</duration></forward>" + stop,
        start + note("C", "start", chord: true, marks: 2) + stop,
        note("E", "start", marks: 0) + note("F", "stop", marks: 0),
        (start + stop).replacingOccurrences(of: "<notations>", with: reference),
        (start + stop).replacingOccurrences(of: "<pitch>", with: "<cue/><pitch>")
    ]
    for body in cases {
        let xml = score([attributes + body])
        let parsed = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8))
        let schedule = try ScoreTimingScheduleBuilder().build(notes: parsed.notes)
        #expect(schedule.generatedNotes.isEmpty)
        #expect(schedule.notationResolutions.allSatisfy { $0.replacesSourceNoteIndices.isEmpty })
        let plan = typedMappingPlan(parsed)
        #expect(plan.noteEvents.count == parsed.notes.filter(\.isSoundingNote).count)
        #expect(plan.noteEvents.allSatisfy { $0.purpose == .source })
        if body.contains("<cue/>") || body.contains(reference) {
            #expect(schedule.notationResolutions.isEmpty)
            #expect(plan.noteEvents.count == (body.contains("<cue/>") ? 0 : 2))
        } else {
            #expect(!schedule.notationResolutions.isEmpty)
        }
    }
}

@Test(arguments: Array(1...8))
func doubleTremoloPlaybackRetainsEachDeclarationAndStrokeCount(marks: Int) throws {
    let body = note("E", "start", marks: marks) + note("C", "start", chord: true, marks: marks)
        + note("F", "stop", staff: 2, marks: marks) + note("D", nil, staff: 2, chord: true)
    let source = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(score([attributes + body]).utf8))
    let timing = try ScoreTimingScheduleBuilder().build(notes: source.notes)
    let ids = source.notes.flatMap(\.performanceNotations).compactMap { $0.sourceID.map(MusicXMLCoreMapping.notationID) }
    try #require(ids.count == 3 && timing.notationResolutions.count == 3)
    #expect(Set(timing.notationResolutions.compactMap(\.sourceNotationID)) == Set(ids))
    #expect(timing.notationResolutions.allSatisfy {
        $0.replacesSourceNoteIndices == [0, 1, 2, 3] && $0.status == .generated
    })
    let count = 2 << marks
    try #require(timing.generatedNotes.count == count * 2)
    let owners = [ids[0], ids[1], ids[2], ids[2]]
    for event in timing.generatedNotes {
        let index = try #require(event.sourceNoteIndices.first)
        #expect(event.sourceNotationID == owners[index])
        #expect(event.sourceNoteIndices.sorted() == [0, 1, 2, 3])
        #expect(event.onTick == event.ordinal * (2 * divisions / count))
        #expect(event.offTick - event.onTick == 2 * divisions / count)
    }
}

@Test func doubleTremoloPlaybackRejectsForeignOrIncompleteChords() throws {
    let parser = MusicXMLParser(ticksPerQuarter: divisions)
    let first = note("E", "start") + note("C", nil, chord: true)
    let stop = note("F", "stop")
    let xml = score([attributes + first + stop])
    let source = try parser.parse(data: Data(xml.utf8)).notes
    let foreign = try parser.parse(data: Data(xml.replacingOccurrences(of: "P1", with: "P2").utf8)).notes
    let split = [source[0], source[1], foreign[2]]
    let incomplete = [source[0], source[2]]
    for timing in try [
        ScoreTimingScheduleBuilder().build(notes: split),
        ScoreTimingScheduleBuilder().build(sourceNotes: source, notes: incomplete)
    ] {
        #expect(timing.generatedNotes.isEmpty)
        #expect(timing.notationResolutions.count == 2)
        #expect(timing.notationResolutions.allSatisfy { $0.replacesSourceNoteIndices.isEmpty })
    }
}

@Test func doubleTremoloPlaybackValidatesOnlySimultaneousKeyOwners() async throws {
    let root = note("E", "start"), stop = note("F", "stop", staff: 2)
    let duplicate = note("E", "start", chord: true)
    let compatible = duplicate.replacingOccurrences(of: ">2</fingering>", with: ">1</fingering>")
    let source = score([attributes + root + compatible + stop])
    let plan = try await prepare(source, name: "simultaneous").performancePlan
    let keys = try #require(plan.physicalKeyPlan?.strokes)
    #expect(keys.count == 16 && plan.noteEvents.count == 24)
    for key in keys {
        let owners = plan.noteEvents.filter { $0.performedOnTick == key.onTick }
        #expect(Set(key.attackEventIDs) == Set(owners.map(\.id)))
        #expect(key.velocity == owners.map(\.velocity).max())
        #expect(key.handAssignment.hand == (key.midiNote == 64 ? .right : .left))
    }
    for invalid in [duplicate, compatible.replacingOccurrences(of: "<staff>1", with: "<staff>2")] {
        let xml = score([attributes + root + invalid + stop])
        do {
            _ = try await prepare(xml, name: "incompatible")
            Issue.record("Contradictory constraints on a shared key must remain visible")
        } catch let ScorePreparationError.unexpected(stage, reason) {
            #expect(stage == "physicalKeyPlan" && reason.contains("physical-key-unison-hand-or-fingering-conflict"))
        }
    }
}

@Test func doubleTremoloPlaybackRespectsExplicitReleaseAndTieProtection() async throws {
    let start = note("E", "start")
    let stop = note("E", "stop", staff: 2)
    let cases = [
        note("E", "start", timing: #" release="0""#),
        start + note("E", nil, chord: true, timing: #" release="0""#)
            .replacingOccurrences(of: ">2</fingering>", with: ">1</fingering>"),
        start.replacingOccurrences(of: "</duration>", with: "</duration><tie type=\"start\"/>")
    ]
    for first in cases {
        do {
            _ = try await prepare(score([attributes + first + stop]), name: "protected")
            Issue.record("A tie or explicit release must not be shortened for rearticulation")
        } catch let ScorePreparationError.unexpected(stage, reason) {
            #expect(stage == "physicalKeyPlan" && reason.contains("physical-key-rearm-gap-missing"))
        }
    }
}

@Test(arguments: [false, true])
func doubleTremoloPlaybackRearmsOnlyTheCurrentKey(slur: Bool) async throws {
    let first = note("C", "start", marks: 2)
        + note("E", nil, chord: true, timing: slur ? "" : #" release="0""#, slur: slur ? "start" : nil)
    let second = note("C", "stop", staff: 2, marks: 2)
        + note("F", nil, staff: 2, chord: true, slur: slur ? "stop" : nil)
    let xml = score([attributes + first + second])
    let plan = try await prepare(xml, name: slur ? "sibling-slur" : "sibling-release").performancePlan
    try #require(plan.noteEvents.count == 16 && plan.physicalKeyPlan?.strokes.count == 16)
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    let shared = plan.noteEvents.filter { $0.midiNote == 60 }
    try #require(shared.count == 8)
    for (index, event) in shared.enumerated() {
        #expect(event.performedOnTick == index * 960)
        #expect(event.handAssignment.hand == (index.isMultiple(of: 2) ? .right : .left))
        #expect(event.contributingPerformedNoteIDs.count == 4)
        if index < 7 {
            #expect(event.performedOffTick < shared[index + 1].performedOnTick)
            #expect(event.performedOffTick > event.performedOnTick)
        } else {
            #expect(event.performedOffTick == 7680)
        }
    }
}

@Test(arguments: [-120, 120, 960], [false, true])
func doubleTremoloPlaybackOffsetsOnlyTheSoundingMember(release: Int, r1: Bool) async throws {
    let first = note("C", "start", marks: 2)
        + note("E", nil, chord: true, timing: #" attack="0.03125" release="-0.03125""#)
    let second = note("D", "stop", staff: 2, marks: 2, timing: #" attack="-0.03125""#)
        + note("F", nil, staff: 2, chord: true, timing: " release=\"\(Double(release) / Double(divisions))\"")
    let xml = score([attributes + first + second], timewise: true)
    let plan = try await prepare(xml, name: "offset-\(release)-\(r1)", r1: r1).performancePlan
    try #require(plan.noteEvents.count == 16)
    #expect((plan.physicalKeyPlan?.strokes.count ?? 0) == (r1 ? 16 : 0))
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    #expect(!plan.approximations.contains { $0.reason.contains("tremolo") })
    for midi in [60, 64, 62, 66] {
        let pulses = plan.noteEvents.filter { $0.midiNote == midi }
        try #require(pulses.count == 4)
        let start = midi == 60 || midi == 64 ? 0 : 960
        let attack = midi == 64 ? 120 : midi == 62 ? -120 : 0
        let tail = midi == 64 ? -120 : midi == 66 ? release : 0
        for (ordinal, pulse) in pulses.enumerated() {
            let tick = start + ordinal * 1920
            #expect(pulse.purpose == .tremolo && pulse.contributingPerformedNoteIDs.count == 4)
            #expect(pulse.performedOnTick == tick + (ordinal == 0 ? attack : 0))
            #expect(pulse.performedOffTick == tick + 960 + (ordinal == 3 ? tail : 0))
        }
    }
}

@Test(arguments: [#" attack="0.25""#, #" release="-0.25""#])
func doubleTremoloPlaybackRejectsOffsetsThatEraseAPulse(timing: String) async throws {
    let body = note("C", "start", marks: 2) + note("E", nil, chord: true, timing: timing)
        + note("D", "stop", staff: 2, marks: 2)
    let xml = score([attributes + body])
    let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let disabled = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: false)
    try #require(disabled.generatedNotes.count == 12)
    #expect(disabled.generatedNotes.allSatisfy { $0.onTick == 960 * $0.ordinal && $0.offTick == $0.onTick + 960 })
    let name = timing.contains("attack") ? "erased-first" : "erased-last"
    let plan = try await prepare(xml, name: name, r1: false).performancePlan
    #expect(plan.noteEvents.count == 3 && plan.noteEvents.allSatisfy { $0.purpose == .source })
    #expect(plan.approximations.contains { $0.reason == "two-note-tremolo-offset-erases-pulse" })
}

@Test func doubleTremoloPlaybackRejectsOffsetsBeforeTheOrigin() async throws {
    let body = note("C", "start", marks: 2) + note("D", "stop", staff: 2, marks: 2, timing: #" attack="-0.5""#)
    let plan = try await prepare(score([attributes + body]), name: "offset-before-origin").performancePlan
    #expect(plan.noteEvents.map(\.purpose) == [.source, .source])
    #expect(plan.noteEvents.map(\.performedOnTick) == [0, 1920])
    #expect(plan.approximations.contains { $0.reason == "two-note-tremolo-offset-before-origin" })
}

@Test(arguments: [[0], [3840], [0, 3840]])
func doubleTremoloPlaybackRetainsGraceMakeTime(insertions: [Int]) async throws {
    let grace = """
    <note><grace make-time="0.125"/><pitch><step>G</step><octave>4</octave></pitch>
    <voice>1</voice><type>eighth</type><staff>1</staff></note>
    """
    let first = note("C", "start", marks: 2) + note("E", nil, chord: true, timing: #" attack="0.03125""#)
    let second = note("D", "stop", staff: 2, marks: 2)
    let xml = score([[attributes, insertions.contains(0) ? grace : "", first,
                      insertions.contains(3840) ? grace : "", second].joined()])
    let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let schedule = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: true)
    let name = "insertion-" + insertions.map(String.init).joined(separator: "-")
    let plan = try await prepare(xml, name: name, r1: false).performancePlan
    let graces = plan.noteEvents.filter { $0.midiNote == 67 }
    try #require(graces.count == insertions.count)
    for (index, tick) in insertions.enumerated() {
        #expect(graces[index].performedOnTick == tick + index * 480)
        #expect(graces[index].performedOffTick == tick + (index + 1) * 480)
    }
    let pulses = plan.noteEvents.filter { $0.purpose == .tremolo }
    try #require(schedule.generatedNotes.count == 12 && pulses.count == 12)
    for event in schedule.generatedNotes {
        let tick = event.ordinal * 960
        let base = tick + insertions.filter { $0 <= tick }.count * 480
        let attack = event.midiNote == 64 && event.ordinal == 0 ? 120 : 0
        #expect(event.onTick == base + attack)
        #expect(event.offTick == base + 960)
        #expect(pulses.contains {
            $0.midiNote == event.midiNote && $0.performedOnTick == event.onTick && $0.performedOffTick == event.offTick
        })
    }
}

private let insertedGrace = """
<note><grace make-time="0.125"/><pitch><step>G</step><octave>4</octave></pitch>
<voice>2</voice><type>eighth</type><staff>1</staff></note>
"""

@Test(arguments: [-600, -480, -120], [false, true])
func doubleTremoloPlaybackSignedAttackAfterGlobalShift(attack: Int, insert: Bool) async throws {
    let shift = insert ? 480 : 0
    let timing = " attack=\"\(Double(attack) / Double(divisions))\""
    for marked in [false, true] {
        let body = note("C", marked ? "start" : nil, marks: 2) + note("E", nil, chord: true, timing: timing)
            + note("D", marked ? "stop" : nil, staff: 2, marks: 2) + note("F", nil, staff: 2, chord: true)
        let xml = score([attributes + (insert ? insertedGrace : "") + body])
        let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
        let timing = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: true)
        let entry = timing[insert ? 2 : 1]
        #expect(entry.onsetOffsetTicks == shift + attack)
        #expect(entry.performedOnTick == max(0, shift + attack))
        #expect(entry.performedOffTick == shift + divisions)
        #expect(entry.releasePolicy == .performanceOffsets)
        let name = "signed-\(shift)-\(attack)-\(marked)"
        let plan = try await prepare(xml, name: name).performancePlan
        let generated = marked && shift + attack >= 0
        let main = plan.noteEvents.filter { $0.midiNote != 67 }
        #expect(main.count == (generated ? 16 : 4))
        #expect(main.allSatisfy { $0.purpose == (generated ? .tremolo : .source) })
        #expect(main.first { $0.midiNote == 60 }?.performedOnTick == shift)
        #expect(main.first { $0.midiNote == 64 }?.performedOnTick == max(0, shift + attack))
        #expect(plan.physicalKeyPlan?.strokes.first { $0.midiNote == 64 }?.onTick == max(0, shift + attack))
        let rejected = plan.approximations.contains { $0.reason == "two-note-tremolo-offset-before-origin" }
        #expect(rejected == (marked && !generated))
    }
}

@Test(arguments: [false, true])
func doubleTremoloPlaybackShiftedRearmPreservesReleasePolicy(marked: Bool) async throws {
    let body = note("C", marked ? "start" : nil, marks: 2) + note("E", nil, chord: true)
        + note("C", marked ? "stop" : nil, staff: 2, marks: 2) + note("F", nil, staff: 2, chord: true)
    let xml = score([attributes + insertedGrace + body], timewise: true)
    let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let timing = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: true)
    #expect(timing[0].releasePolicy == .graceMakeTime)
    #expect(timing.entries.dropFirst().allSatisfy {
        $0.releasePolicy == .writtenDuration && $0.provenance.contains(.grace(kind: .makeTime))
    })
    let plan = try await prepare(xml, name: "shifted-rearm-\(marked)").performancePlan
    let keys = try #require(plan.physicalKeyPlan?.strokes)
    #expect(keys.count == (marked ? 17 : 5))
    let shared = keys.filter { $0.midiNote == 60 }
    try #require(shared.count == (marked ? 8 : 2))
    for (index, key) in shared.enumerated() {
        #expect(key.onTick == 480 + index * (marked ? 960 : 3840))
        if index > 0 { #expect(shared[index - 1].physicalReleaseTick < key.onTick) }
    }
}

@Test(arguments: [[64], [66], [64, 66]])
func doubleTremoloPlaybackMixedDurationsKeepEachSource(short: [Int]) async throws {
    let header = attributes.replacingOccurrences(of: "<divisions>1", with: "<divisions>4")
    func member(_ step: String, midi: Int, role: String, staff: Int) -> String {
        let shorter = short.contains(midi)
        return note(step, role, staff: staff, chord: midi >= 64, marks: 2)
            .replacingOccurrences(of: "<duration>1", with: shorter ? "<duration>2" : "<duration>4")
            .replacingOccurrences(of: "<type>half", with: shorter ? "<type>quarter" : "<type>half")
    }
    let start = member("C", midi: 60, role: "start", staff: 1) + member("E", midi: 64, role: "start", staff: 1)
    let stop = member("D", midi: 62, role: "stop", staff: 2) + member("F", midi: 66, role: "stop", staff: 2)
    let name = "mixed-" + short.map(String.init).joined(separator: "-")
    let result = try await prepare(score([header + start + stop]), name: name)
    let plan = result.performancePlan
    #expect(result.notationProjection.doubleTremoloPairing.occurrences.count == 1)
    #expect(plan.approximations.contains { $0.reason == "two-note-tremolo-mixed-durations" })
    try #require(plan.noteEvents.count == 4)
    for event in plan.noteEvents {
        #expect(event.purpose == .source && event.contributingPerformedNoteIDs == [event.performedNoteID])
        #expect(event.performedOffTick - event.performedOnTick == (short.contains(event.midiNote) ? 1920 : 3840))
    }
}

private let followingGrace = """
<note><grace steal-time-following="12.5"/><pitch><step>G</step><octave>4</octave></pitch>
<voice>1</voice><type>eighth</type><staff>1</staff></note>
"""

private func repeatedTimingScore(_ body: String, tremolo: Bool) -> String {
    let header = attributes.replacingOccurrences(of: "<divisions>1", with: "<divisions>\(divisions)")
    var members = body.replacingOccurrences(of: "<duration>1", with: "<duration>\(divisions)")
    if !tremolo {
        members = members.replacingOccurrences(of: "<type>half", with: "<type>quarter")
            .replacingOccurrences(
                of: "<time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>",
                with: ""
            )
    }
    let start = #"<barline location="left"><repeat direction="forward"/></barline>"#
    let end = #"<barline location="right"><repeat direction="backward" times="3"/></barline>"#
    return score([start + header + members + end])
}

@Test(arguments: [-481, -480, -479, -120, 0, 120], [false, true])
func doubleTremoloPlaybackBorrowCombinesSignedAttackAcrossVisits(attack: Int, marked: Bool) async throws {
    let body = followingGrace + note("C", marked ? "start" : nil, marks: 2)
        + note("E", nil, chord: true, timing: " attack=\"\(attack)\"")
        + note("D", marked ? "stop" : nil, staff: 2, marks: 2) + note("F", nil, staff: 2, chord: true)
    let xml = repeatedTimingScore(body, tremolo: marked)
    let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let entry = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: true)[2]
    #expect(entry.onsetOffsetTicks == attack + 480 && entry.releasePolicy == .graceStealFollowing)
    let plan = try await prepare(xml, name: "borrow-\(attack)-\(marked)").performancePlan
    let keys = try #require(plan.physicalKeyPlan?.strokes)
    for pass in 0..<3 {
        let base = pass * 2 * divisions
        let onset = base + attack + 480
        let generated = marked && onset >= 0
        let main = plan.noteEvents.filter { $0.performedNoteID.occurrenceIndex == pass && $0.midiNote != 67 }
        #expect(main.count == (generated ? 16 : 4))
        #expect(main.allSatisfy { $0.purpose == (generated ? .tremolo : .source) })
        #expect(main.first { $0.midiNote == 60 }?.performedOnTick == base + 480)
        let first = try #require(main.first { $0.midiNote == 64 })
        #expect(first.performedOnTick == max(0, onset))
        #expect(keys.first { $0.id == first.id }?.onTick == first.performedOnTick)
    }
    let rejected = plan.approximations.contains { $0.reason == "two-note-tremolo-offset-before-origin" }
    #expect(rejected == (marked && attack < -480))
}

@Test(arguments: [-120, -60, 0, 120], [false, true])
func timingArpeggioGroupsAndBudgetsSignedAttacks(upper: Int, short: Bool) async throws {
    let lower = upper == -60 ? -120 : upper
    func member(_ step: String, attack: Int, chord: Bool) -> String {
        let release = short ? #" release="-3360""# : ""
        return note(step, nil, chord: chord, timing: " attack=\"\(attack)\"" + release)
            .replacingOccurrences(of: "<notations>", with: #"<notations><arpeggiate direction="up"/>"#)
    }
    let body = member("C", attack: lower, chord: false) + member("E", attack: upper, chord: true)
        + note("D", nil, staff: 2)
    let xml = repeatedTimingScore(body, tremolo: false)
    let plan = try await prepare(xml, name: "roll-\(upper)-\(short)").performancePlan
    // Distinct attacks are separate groups even if both are initially before zero.
    let off = short ? 480 : divisions
    let delay = upper == lower ? min(240, (off - upper) / 4) : 0
    for pass in 0..<3 {
        let base = pass * 2 * divisions
        let members = plan.noteEvents.filter { $0.performedNoteID.occurrenceIndex == pass }
        #expect(members.first { $0.midiNote == 60 }?.performedOnTick == max(0, base + lower))
        let rolled = try #require(members.first { $0.midiNote == 64 })
        #expect(rolled.performedOnTick == max(0, base + upper + delay))
        #expect(rolled.performedOffTick == base + off)
    }
}

@Test(arguments: [3359, 3360, 3361, 4000])
func timingBorrowDelayIsBoundedByRemainingDuration(attack: Int) throws {
    let body = followingGrace + note("C", nil, timing: " attack=\"\(attack)\"") + note("D", nil)
    let xml = repeatedTimingScore(body, tremolo: false)
    let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let entry = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: true)[1]
    let expected = attack + min(480, max(0, divisions - attack))
    #expect(entry.onsetOffsetTicks == expected)
    #expect(entry.performedOnTick == expected)
    #expect(entry.performedOffTick == max(divisions, expected))
    #expect(entry.releaseOffsetTicks == 0)
}

@Test(arguments: [-60, 0, 120])
func timingSlurConnectsDistinctPlayableAttacks(next: Int) async throws {
    let body = note("C", nil, timing: #" attack="-120""#, slur: "start")
        + note("E", nil, chord: true, timing: " attack=\"\(next)\"", slur: "stop") + note("D", nil)
    let xml = repeatedTimingScore(body, tremolo: false)
    let plan = try await prepare(xml, name: "slur-\(next)").performancePlan
    let lower = plan.noteEvents.filter { $0.midiNote == 60 }
    try #require(lower.count == 3)
    for (pass, event) in lower.enumerated() {
        let base = pass * 2 * divisions
        let target = base + next
        #expect(event.performedOnTick == max(0, base - 120))
        #expect(event.performedOffTick == (target > 0 ? target : base + divisions))
    }
}

@Test(arguments: [-3842, -3840, -3838, -120, 0, 120])
func timingStaccatoPreservesOnePlayableTick(attack: Int) async throws {
    let first = note("C", nil, timing: " attack=\"\(attack)\"")
        .replacingOccurrences(of: "<notations>", with: "<notations><articulations><staccato/></articulations>")
    let xml = repeatedTimingScore(first + note("D", nil), tremolo: false)
    let plan = try await prepare(xml, name: "staccato-\(attack)").performancePlan
    let events = plan.noteEvents.filter { $0.midiNote == 60 }
    try #require(events.count == 3)
    for (pass, event) in events.enumerated() {
        let base = pass * 2 * divisions
        let on = max(0, base + attack)
        #expect(event.performedOnTick == on)
        #expect(event.performedOffTick == max(on + 1, base + (divisions + attack) / 2))
    }
}

@Test(arguments: ["staccatissimo", "staccato", "detached-legato", "tenuto"])
func timingWideSignedIntervalsKeepExactArticulation(mark: String) throws {
    let offsets = #" attack="-2401919801264263" release="2401919801264263""#
    let root = note("C", nil, timing: offsets)
        .replacingOccurrences(of: "<notations>", with: "<notations><articulations><\(mark)/></articulations>")
    let xml = score([attributes + root + note("D", nil)])
    let notes = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let magnitude = try #require(notes[0].releaseTicks)
    try #require(notes[0].attackTicks == -magnitude && magnitude > Int.max / 2)
    let entry = try ScoreTimingScheduleBuilder().build(notes: notes, performanceTimingEnabled: true)[0]
    // The two offsets cancel exactly at the midpoint, even above Double precision.
    let expected = switch mark {
    case "staccatissimo": 1
    case "staccato": divisions / 2
    case "detached-legato": magnitude / 2 + 3 * divisions / 4
    default: magnitude + divisions
    }
    #expect(entry.onsetOffsetTicks == -magnitude && entry.performedOnTick == 0)
    #expect(entry.performedOffTick == expected)
}

@Test(arguments: ["expired", "active", "grace"])
func timingRejectsUnrepresentableOffsetsBeforeGeneratingEvents(kind: String) async throws {
    let member = kind == "grace" ? 1 : 0
    let field = member == 1 ? "onset-offset" : "release-offset"
    let attack = #" attack="-2401919801264264""#
    var first = note("C", nil, timing: member == 1 ? "" : attack + #" release="-2401919801264264""#)
    let fraction = kind == "active" ? 25 : 100
    if kind == "active" {
        first = note("C", nil, timing: #" attack="-4" release="-2401919801264263""#)
            .replacingOccurrences(of: "<duration>1", with: "<duration>2401919801264264")
    }
    let grace = followingGrace.replacingOccurrences(of: #"steal-time-following="12.5""#,
                                                    with: "steal-time-previous=\"\(fraction)\"")
        .replacingOccurrences(of: "<note>", with: member == 1 ? "<note\(attack)>" : "<note>")
    let xml = score([attributes + first + grace])
    let parsed = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8))
    let id = MusicXMLCoreMapping.noteOccurrence(try #require(parsed.notes[member].performedID))
    let original = try #require(member == 1 ? parsed.notes[1].attackTicks : parsed.notes[0].releaseTicks)
    let offset = Int128(original) - (kind == "active" ? 19456 : 3839)
    try #require(offset < Int128(Int.min))
    let expected = "\(field)-out-of-range:note-index=\(member):\(id):\(offset)"
    func check(_ error: Error) throws {
        guard case ScorePreparationError.unexpected(let stage, let reason) = error else { throw error }
        #expect(stage == "timingSchedule")
        #expect(reason == expected)
    }
    do {
        _ = try ScoreTimingScheduleBuilder().build(notes: parsed.notes, performanceTimingEnabled: true)
        Issue.record("Unrepresentable timing reached the event generator")
    } catch { try check(error) }
    for r1 in [false, true] {
        do {
            _ = try await prepare(xml, name: "invalid-offset-\(kind)-\(r1)", r1: r1)
            Issue.record("Unrepresentable timing reached the performance plan")
        } catch { try check(error) }
    }
}

@Test(arguments: ["written", "group", "prefix", "both", "full", "decimal"])
func timingChecksWideWrittenAndGraceQuantities(kind: String) throws {
    let xml = score([attributes + note("C", nil, timing: #" attack="0""#) + note("E", nil, chord: true) + note("D", nil)])
    let source = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let quantity = try #require(source[0].performance.attack?.quantity)
    let half = Int.max / 2 + 1
    func item(_ index: Int, _ tick: Int, _ duration: Int, make: Int? = nil, steal: Double? = nil) -> MusicXMLNoteEvent {
        let seed = source[index]
        var performance = MusicXMLNotePerformance()
        if let make { performance.grace = .init(makeTime: .init(quantity: quantity, ticks: make)) }
        if let steal {
            performance.grace = .init(stealTimePrevious: .init(value: steal),
                                      stealTimeFollowing: kind == "both" ? .init(value: steal) : nil)
        }
        return .init(sourceID: seed.sourceID, partID: seed.partID, measureNumber: 1, tick: tick,
                     durationTicks: duration, writtenPitch: seed.writtenPitch, performance: performance,
                     isRest: false, isChord: false, isGrace: performance.grace != nil, staff: 1, voice: 1)
    }
    let builder = ScoreTimingScheduleBuilder()
    if kind == "both" {
        let duration = Int.max - divisions
        let notes = [item(0, 0, duration), item(1, divisions, 0, steal: 75), item(2, divisions, duration)]
        let timing = try builder.build(notes: notes)
        let side = Int((Int128(duration) * 3 + 2) / 4)
        #expect(side > Int.max / 2)
        #expect(timing[0].releaseOffsetTicks == -side && timing[2].onsetOffsetTicks == side)
        #expect(timing[1].onsetOffsetTicks == -side && timing[1].releaseOffsetTicks == side)
        #expect(timing[1].performedOnTick == 0 && timing[1].performedOffTick == divisions + side)
    } else if kind == "full" || kind == "decimal" {
        let duration = kind == "full" ? Int.max : 15
        let timing = try builder.build(notes: [item(0, 0, duration), item(1, divisions, 0, steal: kind == "full" ? 100 : 30)])
        #expect(timing[0].performedOffTick == (kind == "full" ? 1 : 10))
    } else {
        let tick = kind == "prefix" ? divisions : 0
        func notes(excess: Bool) -> [MusicXMLNoteEvent] {
            if kind == "written" { return [item(0, excess ? Int.max : Int.max - 1, 1)] }
            return [item(0, 0, 0, make: half), item(1, tick, 0, make: excess ? half : half - tick - 1)]
        }
        let boundary = try builder.build(notes: notes(excess: false))
        #expect(boundary.entries.last?.performedOffTick == Int.max)
        do {
            _ = try builder.build(notes: notes(excess: true))
            Issue.record("Unrepresentable tick passed validation")
        } catch ScorePreparationError.unexpected(let stage, let reason) {
            #expect(stage == "timingSchedule")
            #expect(reason.hasPrefix(kind == "written" ? "written-release-out-of-range:" : "make-time-shift-out-of-range:"))
            #expect(reason.hasSuffix(":\(Int128(Int.max) + 1)"))
        }
    }
}

@Test(arguments: [false, true])
func doubleTremoloPlaybackChecksOnlyTheResolvedPulseInterval(overflow: Bool) throws {
    let width = overflow ? 4_000 : 500
    let shift = overflow ? 4_000 : 1_000
    let header = attributes.replacingOccurrences(of: "<divisions>1", with: "<divisions>\(divisions)")
    let grace = insertedGrace.replacingOccurrences(of: "0.125", with: String(shift))
    func endpoint(_ step: String, role: String, staff: Int) -> String {
        let release = overflow && role == "start" ? 0 : -shift
        return note(step, role, staff: staff, marks: 1, timing: " attack=\"-\(shift)\" release=\"\(release)\"")
            .replacingOccurrences(of: "<duration>1", with: "<duration>\(width)")
    }
    let xml = score([header + grace + endpoint("C", role: "start", staff: 1) + endpoint("D", role: "stop", staff: 2)])
    let source = try MusicXMLParser(ticksPerQuarter: divisions).parse(data: Data(xml.utf8)).notes
    let start = Int.max - 2 * width
    var expanded = [source[0]]
    for (i, n) in source.dropFirst().enumerated() {
        expanded.append(.init(sourceID: n.sourceID, partID: n.partID, measureNumber: n.measureNumber,
                              tick: start + i * width, durationTicks: n.durationTicks, writtenPitch: n.writtenPitch,
                              writtenRhythm: n.writtenRhythm, performance: n.performance, isRest: false, isChord: false,
                              staff: n.staff, voice: n.voice, performanceNotations: n.performanceNotations))
    }
    do {
        let result = try ScoreTimingScheduleBuilder().build(
            sourceNotes: source, notes: expanded, performanceTimingEnabled: true)
        try #require(!overflow && result.generatedNotes.count == 2)
        for (i, pulse) in result.generatedNotes.enumerated() {
            #expect(pulse.onTick == start + i * width && pulse.offTick == start + (i + 1) * width)
            #expect(pulse.sourceNoteIndices == (i == 0 ? [1, 2] : [2, 1]))
        }
    } catch ScorePreparationError.unexpected(let stage, let reason) {
        #expect(overflow && stage == "timingSchedule")
        #expect(reason.hasPrefix("tremolo-release-out-of-range:note-index=1:"))
        #expect(reason.hasSuffix(":\(Int128(Int.max) + 2_000)"))
    }
}
