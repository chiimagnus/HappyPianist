import Foundation
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
@testable import ScorePreparation
import Testing

private let preparedTiedTempo = "<beat-unit>quarter</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit></beat-unit-tied><per-minute>80</per-minute>"

private func tempoPreparationXML(
    _ content: String, timewise: Bool, hidden: Bool = false, soundTempo: String? = nil,
    middleDirection: String = "", initialDirection: String = ""
) -> Data {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let sound = soundTempo.map { " tempo=\"\($0)\"" } ?? ""
    let body = """
    <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
    <direction placement="above"><direction-type><metronome print-object="\(hidden ? "no" : "yes")">\(content)</metronome></direction-type><staff>1</staff><sound damper-pedal="yes"\(sound)/></direction>\(initialDirection)
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>eighth</type></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><type>eighth</type></note>
    <sound damper-pedal="no"/>\(middleDirection)
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>8</duration><type>half</type></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let root = timewise ? "score-timewise" : "score-partwise"
    let measures = timewise
        ? "<measure number=\"1\"><part id=\"P1\">\(body)</part></measure>"
        : "<part id=\"P1\"><measure number=\"1\">\(body)</measure></part>"
    return Data("<\(root) version=\"4.0\">\(header)\(measures)</\(root)>".utf8)
}

private func prepareMetronomeTempo(_ data: Data, order: MusicXMLScoreOrder, named name: String) async throws -> PreparedScorePerformance {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".musicxml")
    try data.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let input = try await ScorePreparationService().preparePerformanceSource(
        songID: UUID(uuidString: "8D443D2A-3030-4732-834A-6B0D5A0B8F54")!,
        from: url, options: .init(scoreOrder: order))
    let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
    let facts = try input.preparePerformance(handAssignments: hands)
    let prepared = try facts.project(performancePlan: facts.performancePlan)
    #expect(prepared.scoreContext.sourceScore.source?.originalData == data)
    #expect(prepared.scoreContext.orderSelection.approximationReason == nil)
    if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_METRONOME_TEMPO_EVIDENCE"] {
        let root = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try data.write(to: root.appendingPathComponent(name + ".musicxml"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(prepared.performancePlan).write(to: root.appendingPathComponent(name + ".plan.json"))
        let map = ScoreTempoMap(performanceEvents: prepared.performancePlan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: prepared.performancePlan, tempoMap: map, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: map.timeSeconds(atTick:), startTick: 0)
        let timing: [String: Any] = [
            "ticks": timeline.events.map(\.tick),
            "seconds": schedule.orderedScheduledEvents.map(\.timeSeconds),
            "tempoTicks": prepared.performancePlan.tempoEvents.map(\.tick),
            "quarterBPM": prepared.performancePlan.tempoEvents.map(\.quarterBPM),
            "noteCount": prepared.performancePlan.noteEvents.count,
            "controllerCount": prepared.performancePlan.controllerEvents.count
        ]
        try JSONSerialization.data(withJSONObject: timing, options: [.prettyPrinted, .sortedKeys])
            .write(to: root.appendingPathComponent(name + ".timing.json"))
    }
    return prepared
}

@Test(arguments: [false, true], [MusicXMLScoreOrder.written, .performed])
private func metronomeTempoPreparationReachesPlanAndActualChannelSchedule(timewise: Bool, order: MusicXMLScoreOrder) async throws {
    let suffix = "\(timewise)-\(order.rawValue)"
    let compound = try await prepareMetronomeTempo(
        tempoPreparationXML(preparedTiedTempo, timewise: timewise), order: order, named: "compound-\(suffix)")
    let equivalent = try await prepareMetronomeTempo(tempoPreparationXML(
        "<beat-unit>quarter</beat-unit><per-minute>120</per-minute>", timewise: timewise),
        order: order, named: "simple-equivalent-\(suffix)")
    let hidden = try await prepareMetronomeTempo(tempoPreparationXML(
        preparedTiedTempo, timewise: timewise, hidden: true), order: order, named: "hidden-\(suffix)")
    let sound = try await prepareMetronomeTempo(tempoPreparationXML(
        preparedTiedTempo, timewise: timewise, soundTempo: "90"), order: order, named: "sound-\(suffix)")
    let visits = order == .performed ? 2 : 1
    let plan = compound.performancePlan
    #expect(plan.noteEvents.count == 4 * visits && plan.controllerEvents.count == 2 * visits)
    #expect(plan.noteEvents == equivalent.performancePlan.noteEvents && plan.noteEvents == hidden.performancePlan.noteEvents)
    #expect(plan.noteEvents == sound.performancePlan.noteEvents)
    #expect(plan.controllerEvents == equivalent.performancePlan.controllerEvents
        && plan.controllerEvents == hidden.performancePlan.controllerEvents
        && plan.controllerEvents == sound.performancePlan.controllerEvents)
    #expect(plan.tempoEvents == equivalent.performancePlan.tempoEvents && plan.tempoEvents == hidden.performancePlan.tempoEvents)
    #expect(plan.tempoEvents.map(\.quarterBPM) == Array(repeating: 120, count: visits))
    #expect(sound.performancePlan.tempoEvents.map(\.quarterBPM) == Array(repeating: 90, count: visits))
    #expect(compound.writtenNotationProjection.marks.first { $0.kind == .tempo }?.text == "♩ ♪ = 80")

    for prepared in [compound, sound] {
        let plan = prepared.performancePlan
        let map = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: map, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: map.timeSeconds(atTick:), startTick: 0)
        let channel = schedule.channelEvents(tickToSeconds: map.timeSeconds(atTick:))
        let onsets = channel.compactMap { event -> Double? in
            if case .noteOn = event.kind { event.timeSeconds } else { nil }
        }
        let rate = try #require(plan.tempoEvents.first?.quarterBPM)
        let expected = (0..<visits).flatMap { visit in [0.0, 0.5, 1.0, 2.0].map { ($0 + 4 * Double(visit)) * 60 / rate } }
        #expect(onsets.count == expected.count)
        for (actual, expected) in zip(onsets, expected) { #expect(abs(actual - expected) < 1e-9) }
        #expect(abs(map.timeSeconds(atTick: visits * 15360) - Double(visits) * 240 / rate) < 1e-9)
        #expect(channel.filter { if case .noteOff = $0.kind { true } else { false } }.count == 4 * visits)
        #expect(channel.filter { if case .controlChange = $0.kind { true } else { false } }.count == 2 * visits)
    }
}

@Test(arguments: [false, true], [MusicXMLScoreOrder.written, .performed])
private func metronomeTempoPreparationOffsetsAndRepeatsReachOneClock(timewise: Bool, order: MusicXMLScoreOrder) async throws {
    let change = """
    <direction><direction-type><metronome><beat-unit>half</beat-unit><per-minute>120</per-minute></metronome></direction-type><offset sound="yes">4</offset><staff>1</staff></direction>
    """
    let prepared = try await prepareMetronomeTempo(tempoPreparationXML(
        preparedTiedTempo, timewise: timewise, middleDirection: change), order: order,
        named: "offset-change-\(timewise)-\(order.rawValue)")
    let plan = prepared.performancePlan
    let visits = order == .performed ? 2 : 1
    #expect(plan.tempoEvents.map(\.tick) == (visits == 2 ? [0, 7680, 15360, 23040] : [0, 7680]))
    #expect(plan.tempoEvents.map(\.quarterBPM) == (visits == 2 ? [120, 240, 120, 240] : [120, 240]))
    let map = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    #expect(abs(map.timeSeconds(atTick: 7680) - 1) < 1e-9)
    #expect(abs(map.timeSeconds(atTick: 15360 * visits) - 1.5 * Double(visits)) < 1e-9)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: map, handSelection: .both, transportStartTick: 3840)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: map.timeSeconds(atTick:), startTick: 3840)
    #expect(abs(schedule.timeSeconds(atTick: 7680, tickToSeconds: map.timeSeconds(atTick:)) - 0.5) < 1e-9)
    #expect(abs(schedule.timeSeconds(atTick: 15360 * visits, tickToSeconds: map.timeSeconds(atTick:))
        - (1.5 * Double(visits) - 0.5)) < 1e-9)
    let source = prepared.scoreContext.sourceScore
    #expect(source.tempoEvents.map(\.tick) == [0, 7680])
    #expect(source.tempoEvents.first?.notationBeatUnits == [.init(noteType: .quarter), .init(noteType: .eighth)])
    #expect(prepared.scoreContext.preparedScore.tempoEvents.allSatisfy {
        $0.sourceDeclarations.allSatisfy { $0.tick == 0 || $0.tick == 7680 }
    })
}

@Test(arguments: [
    ("maxima", 2048.0), ("long", 1024), ("breve", 512), ("whole", 256), ("half", 128),
    ("quarter", 64), ("eighth", 32), ("16th", 16), ("32nd", 8), ("64th", 4),
    ("128th", 2), ("256th", 1), ("512th", 0.5), ("1024th", 0.25)
])
private func metronomeTempoPreparationEveryUnitUsesQuarterBasedSeconds(example: (String, Double)) async throws {
    for timewise in [false, true] {
        let prepared = try await prepareMetronomeTempo(tempoPreparationXML(
            "<beat-unit>\(example.0)</beat-unit><per-minute>64</per-minute>", timewise: timewise),
            order: .written, named: "unit-\(example.0)-\(timewise)")
        let plan = prepared.performancePlan
        #expect(plan.tempoEvents.map(\.quarterBPM) == [example.1])
        let map = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        #expect(abs(map.timeSeconds(atTick: 3840) - 60 / example.1) < 1e-9)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: map, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: map.timeSeconds(atTick:), startTick: 0)
        let onsets = schedule.channelEvents(tickToSeconds: map.timeSeconds(atTick:)).compactMap { event -> Double? in
            if case .noteOn = event.kind { event.timeSeconds } else { nil }
        }
        #expect(onsets.count == 4)
        #expect(abs(try #require(onsets.last) - 120 / example.1) < 1e-9)
    }
}

private func preparedClockClose(_ actual: Double, _ expected: Double) -> Bool {
    guard actual.isFinite else { return false }
    if expected == 0 { return actual == 0 }
    return actual > 0 && abs(actual - expected) <= max(abs(expected) * 1e-12, expected.ulp * 8)
}

@Test(arguments: [false, true], [1e-5, 1e-200])
private func tempoClockPreparationKeepsVerySlowRatesThroughRepeatedSchedule(timewise: Bool, bpm: Double) async throws {
    let content = "<beat-unit>quarter</beat-unit><per-minute>\(bpm)</per-minute>"
    let prepared = try await prepareMetronomeTempo(tempoPreparationXML(content, timewise: timewise),
        order: .performed, named: "clock-slow-\(timewise)-\(bpm)")
    let plan = prepared.performancePlan
    #expect(plan.tempoEvents.map(\.quarterBPM) == [bpm, bpm])
    #expect(plan.noteEvents.count == 8 && plan.controllerEvents.count == 4)
    let map = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: map, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: map.timeSeconds(atTick:), startTick: 0)
    let channel = schedule.channelEvents(tickToSeconds: map.timeSeconds(atTick:))
    let onsets = channel.compactMap { event -> Double? in
        if case .noteOn = event.kind { event.timeSeconds } else { nil }
    }
    let quarterSeconds = 60 / bpm
    let expected = [0.0, 0.5, 1, 2, 4, 4.5, 5, 6].map { $0 * quarterSeconds }
    #expect(onsets.count == expected.count)
    for (actual, wanted) in zip(onsets, expected) { #expect(preparedClockClose(actual, wanted)) }
    #expect(preparedClockClose(map.timeSeconds(atTick: 8 * ScoreTimebase.ticksPerQuarter), 8 * quarterSeconds))
    #expect(channel.filter { if case .noteOff = $0.kind { true } else { false } }.count == 8)
    #expect(channel.filter { if case .controlChange = $0.kind { true } else { false } }.count == 4)
}

@Test(arguments: [false, true], [false, true])
private func tempoClockPreparationUsesActualWordsRampForScheduleAndResume(timewise: Bool, accelerando: Bool) async throws {
    let q = ScoreTimebase.ticksPerQuarter
    let first = accelerando ? 60 : 120
    let last = accelerando ? 120 : 60
    let word = accelerando ? "accelerando" : "ritardando"
    let words = "<direction><direction-type><words>\(word)</words></direction-type><staff>1</staff></direction>"
    let change = """
    <direction><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>\(last)</per-minute></metronome></direction-type><offset sound="yes">4</offset><staff>1</staff></direction>
    """
    let prepared = try await prepareMetronomeTempo(tempoPreparationXML(
        "<beat-unit>quarter</beat-unit><per-minute>\(first)</per-minute>", timewise: timewise,
        middleDirection: change, initialDirection: words), order: .written,
        named: "clock-words-ramp-\(timewise)-\(accelerando)")
    let plan = prepared.performancePlan
    let ramp = try #require(plan.tempoEvents.first { $0.endTick != nil })
    #expect(plan.tempoEvents.filter { $0.endTick != nil }.count == 1)
    #expect(ramp.sourceDirectionID != nil && ramp.tick == 0 && ramp.endTick == 2 * q)
    #expect(ramp.quarterBPM == Double(first) && ramp.endQuarterBPM == Double(last))
    #expect(plan.noteEvents.map(\.writtenOnTick) == [0, q / 2, q, 2 * q])
    #expect(plan.noteEvents.map(\.performedOnTick) == [0, q / 2, q, 2 * q])
    #expect(plan.controllerEvents.count == 2)
    let map = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: map, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: map.timeSeconds(atTick:), startTick: 0)
    let expected: [Double] = accelerando
        ? [0, 2 * log(1.25), 2 * log(1.5), 2 * log(2)]
        : [0, -2 * log(0.875), -2 * log(0.75), -2 * log(0.5)]
    let channel = schedule.channelEvents(tickToSeconds: map.timeSeconds(atTick:))
    let onsets = channel.compactMap { event -> Double? in
        if case .noteOn = event.kind { event.timeSeconds } else { nil }
    }
    #expect(onsets.count == expected.count)
    for (actual, wanted) in zip(onsets, expected) { #expect(preparedClockClose(actual, wanted)) }
    #expect(preparedClockClose(map.timeSeconds(atTick: 4 * q), 2 * log(2) + 120 / Double(last)))
    #expect(channel.filter { if case .noteOff = $0.kind { true } else { false } }.count == 4)
    #expect(channel.filter { if case .controlChange = $0.kind { true } else { false } }.count == 2)

    let resumed = ScorePerformanceTimeline.build(plan: plan, tempoMap: map, handSelection: .both, transportStartTick: q)
    let resumedSchedule = ScorePerformanceTimeSchedule(timeline: resumed, tickToSeconds: map.timeSeconds(atTick:), startTick: q)
    let cutTick = q + q / 2
    let expectedCut = accelerando ? 2 * log(1.75 / 1.5) : -2 * log(0.625 / 0.75)
    #expect(preparedClockClose(resumedSchedule.timeSeconds(atTick: cutTick, tickToSeconds: map.timeSeconds(atTick:)), expectedCut))
    let cut = resumedSchedule.channelEvents(tickToSeconds: map.timeSeconds(atTick:), endTick: cutTick)
    let release = try #require(cut.last { $0.kind == .noteOff(midi: 64) })
    #expect(preparedClockClose(release.timeSeconds, expectedCut))
}
