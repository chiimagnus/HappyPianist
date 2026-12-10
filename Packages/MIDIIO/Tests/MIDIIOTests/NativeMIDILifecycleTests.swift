import CoreMIDI
import Darwin
import Foundation
import MIDIIO
import os
import Testing

private enum NativeMIDITestError: Error { case timeout }

private func firstMatching<T: Sendable>(
    in stream: AsyncStream<T>,
    matching: @escaping @Sendable (T) -> Bool
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask {
            for await value in stream where matching(value) { return value }
            throw NativeMIDITestError.timeout
        }
        group.addTask {
            try await Task.sleep(for: .seconds(3))
            throw NativeMIDITestError.timeout
        }
        defer { group.cancelAll() }
        return try #require(try await group.next())
    }
}

private func uniqueID(_ endpoint: MIDIEndpointRef) throws -> Int32 {
    var id: Int32 = 0
    try #require(MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &id) == noErr)
    return id
}

private func publish(_ words: [UInt32], protocolID: MIDIProtocolID, from source: MIDIEndpointRef) throws {
    var list = MIDIEventList()
    try withUnsafeMutablePointer(to: &list) { listPointer in
        let first = MIDIEventListInit(listPointer, protocolID)
        try words.withUnsafeBufferPointer { buffer in
            let base = try #require(buffer.baseAddress)
            _ = MIDIEventListAdd(listPointer, MemoryLayout<MIDIEventList>.size, first, mach_absolute_time(), buffer.count, base)
        }
        try #require(MIDIReceivedEventList(source, listPointer) == noErr)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MIDIIO_VIRTUAL_ENDPOINT_PROBE"] == "1", "Requires permission to create virtual CoreMIDI endpoints"))
func nativeVirtualSourcesPreserveProtocolAndSelectionAcrossRestart() async throws {
    var client: MIDIClientRef = 0
    try #require(MIDIClientCreateWithBlock("MIDIIO-test-client" as CFString, &client, { _ in }) == noErr)
    defer { MIDIClientDispose(client) }
    let name = UUID().uuidString
    var source1: MIDIEndpointRef = 0
    var source2: MIDIEndpointRef = 0
    try #require(MIDISourceCreateWithProtocol(client, "\(name)-MIDI1" as CFString, ._1_0, &source1) == noErr)
    defer { MIDIEndpointDispose(source1) }
    try #require(MIDISourceCreateWithProtocol(client, "\(name)-MIDI2" as CFString, ._2_0, &source2) == noErr)
    defer { MIDIEndpointDispose(source2) }
    let id1 = try uniqueID(source1)
    let id2 = try uniqueID(source2)
    let input = CoreMIDIInputEventSourceService(selection: .endpointUniqueID(id1))
    defer { input.stop() }
    let stream1 = input.midi1EventsStream()
    try input.start()
    try input.start()
    #expect(Set(input.availableSources().map(\.id)).isSuperset(of: [id1, id2]))
    let first = MIDI1UPNoteOn(0, 2, 60, 96)
    let second = MIDI2NoteOn(0, 4, 64, 0, 0, 32768)
    try publish([second.word0, second.word1], protocolID: ._2_0, from: source2)
    try publish([first], protocolID: ._1_0, from: source1)
    let event1 = try await firstMatching(in: stream1) { $0.source.identifier == .endpointUniqueID(id1) }
    #expect(event1.kind == .noteOn(note: 60, velocity: 96))
    #expect(event1.channel == 3)
    #expect(event1.sourceTimestamp != nil)
    input.stop()
    input.stop()
    try input.start()
    let restartedStream = input.midi1EventsStream()
    try publish([first], protocolID: ._1_0, from: source1)
    let restarted = try await firstMatching(in: restartedStream) { $0.source.identifier == .endpointUniqueID(id1) }
    #expect(restarted.observationID != event1.observationID)
    input.stop()
    // A distinct selection must subscribe to the second endpoint using MIDI 2.0.
    let input2 = CoreMIDIInputEventSourceService(selection: .endpointUniqueID(id2))
    defer { input2.stop() }
    let selected = input2.midi2EventsStream()
    try input2.start()
    try publish([second.word0, second.word1], protocolID: ._2_0, from: source2)
    let event2 = try await firstMatching(in: selected) { $0.source.identifier == .endpointUniqueID(id2) }
    #expect(event2.kind == .noteOn(note: 64, velocity16: 32768))
    #expect(event2.channel == 5)
    #expect(event2.sourceTimestamp != nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MIDIIO_VIRTUAL_ENDPOINT_PROBE"] == "1", "Requires permission to create virtual CoreMIDI endpoints"))
func nativeVirtualDestinationReceivesMIDI1AndSupportsFlushAndRestart() async throws {
    var client: MIDIClientRef = 0
    try #require(MIDIClientCreateWithBlock("MIDIIO-test-output" as CFString, &client, { _ in }) == noErr)
    defer { MIDIClientDispose(client) }
    let (stream, continuation) = AsyncStream<UInt32>.makeStream(bufferingPolicy: .bufferingNewest(8))
    defer { continuation.finish() }
    var destination: MIDIEndpointRef = 0
    let name = UUID().uuidString
    try #require(MIDIDestinationCreateWithProtocol(client, name as CFString, ._1_0, &destination) { list, _ in
        guard list.pointee.numPackets > 0, list.pointee.packet.wordCount > 0 else { return }
        continuation.yield(list.pointee.packet.words.0)
    } == noErr)
    defer { MIDIEndpointDispose(destination) }
    let id = try uniqueID(destination)
    let output = CoreMIDIOutputService()
    defer { output.stop() }
    try output.start()
    #expect(output.listDestinations().contains { $0.id == id })
    try output.sendNoteOn(note: 60, velocity: 96, channel: 2, destinationUniqueID: id)
    let on = MIDI1UPNoteOn(0, 2, 60, 96)
    #expect(try await firstMatching(in: stream) { $0 == on } == on)
    try output.flushScheduledMessages(destinationUniqueID: id)
    output.stop()
    try output.start()
    try output.sendNoteOff(note: 60, channel: 2, destinationUniqueID: id)
    let off = MIDI1UPNoteOff(0, 2, 60, 0)
    #expect(try await firstMatching(in: stream) { $0 == off } == off)
}

@Test
func nativePortsEnumerateAndReleaseWithoutSendingToPhysicalDevices() throws {
    let output = CoreMIDIOutputService()
    defer { output.stop() }
    try output.start()
    let existingDestinationIDs = Set(output.listDestinations().map(\.id))
    let missingDestination = try #require((1...100).map { Int32.max - Int32($0) }.first { !existingDestinationIDs.contains($0) })
    try output.flushScheduledMessages(destinationUniqueID: missingDestination)
    do {
        try output.sendNoteOn(note: 60, velocity: 96, channel: 0, destinationUniqueID: missingDestination)
        Issue.record("Nonexistent endpoint unexpectedly resolved")
    } catch let CoreMIDIOutputServiceError.destinationNotFound(id) {
        #expect(id == missingDestination)
    }
    output.stop()
    output.stop()
    try output.start()
    _ = output.listDestinations()
    output.stop()

    let available = Set(CoreMIDIInputEventSourceService().availableSources().map(\.id))
    let missingSource = try #require((1...100).map { Int32.max - Int32($0) }.first { !available.contains($0) })
    let input = CoreMIDIInputEventSourceService(selection: .endpointUniqueID(missingSource))
    defer { input.stop() }
    let reports = OSAllocatedUnfairLock(initialState: [MIDIInputSourceAvailability]())
    input.onSourceAvailabilityChange = { availability in reports.withLock { $0.append(availability) } }
    try input.start()
    try input.refreshSources()
    input.stop()
    input.stop()
    try input.start()
    let observed = reports.withLock { $0 }
    #expect(observed.count >= 3)
    #expect(observed.allSatisfy { $0 == .selectedEndpointUnavailable(missingSource) })
}
