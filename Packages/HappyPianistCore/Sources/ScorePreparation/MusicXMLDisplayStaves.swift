import Foundation
import MusicCore
import MusicXML
#if os(visionOS)
import os
#endif

public enum ScoreStaffLayoutPreparationError: Error, Equatable, Sendable {
    case storageSizeNotRepresentable
    case insufficientNativeMemory(minimumBytes: UInt64, ceilingBytes: UInt64)
    case unmappedScope(partID: String, staff: Int)
}

/// One admitted projection of source part/staff identities into the written score.
/// Performance hands consume the unchanged source identities independently.
struct MusicXMLDisplayStaves: Sendable {
    let sourceStaffNumbers: [String: [Int]]
    let scopes: [Int: ScoreEventScope]
    private let displayNumbers: [String: [Int: Int]]

    init(score: MusicXMLScore, instruments: [MusicXMLLogicalInstrument] = [],
         storageCeiling: UInt64 = nativeStorageCeiling()) throws {
        let parts = Set(score.measures.map(\.partID) + score.notes.map(\.partID))
        var seen: Set<String> = []
        var order = (score.partMetadata.map(\.partID) + score.measures.map(\.partID) + parts.sorted())
            .filter { parts.contains($0) && seen.insert($0).inserted }
        for instrument in instruments {
            let roles = Dictionary(instrument.grandStaffPartAssignments.map { ($0.partID, $0.role.displayStaff) },
                                   uniquingKeysWith: { first, _ in first })
            let positions = order.indices.filter { roles[order[$0]] != nil }
            let ordered = positions.map { order[$0] }.sorted { roles[$0]! < roles[$1]! }
            for (index, part) in zip(positions, ordered) { order[index] = part }
        }
        var counts = Dictionary(uniqueKeysWithValues: order.map { ($0, 1) })
        var referenced: [String: Set<Int>] = [:]
        func include(_ staff: Int?, part: String) {
            guard counts[part] != nil else { return }
            referenced[part, default: []].insert(staff ?? 1)
        }
        func include(_ scope: MusicXMLScope) { include(scope.staff, part: scope.partID) }
        for note in score.notes { include(note.staff, part: note.partID) }
        for event in score.clefEvents { include(event.scope.staff ?? event.clef.staffNumber, part: event.scope.partID) }
        for scope in score.keySignatureEvents.map(\.scope) + score.timeSignatureEvents.map(\.scope)
            + score.writtenDirections.map(\.scope) + score.writtenWedgeEvents.map(\.scope)
            + score.writtenFermataEvents.map(\.scope) + score.wordsEvents.map(\.scope)
            + score.tempoEvents.map(\.scope) + score.dynamicEvents.map(\.scope)
            + score.octaveShiftEvents.map(\.scope) { include(scope) }
        for event in score.pedalEvents { include(event.staff, part: event.partID) }
        for reference in score.referenceAttributes {
            for event in reference.clefs { include(event.scope.staff ?? event.clef.staffNumber, part: event.scope.partID) }
            for scope in reference.keys.map(\.scope) + reference.meters.map(\.scope) { include(scope) }
        }
        for declaration in score.writtenAttributes {
            let part = declaration.sourceMeasureID.partID
            switch declaration.content {
            case let .staves(count):
                if let count { counts[part, default: 1] = max(counts[part] ?? 1, count) }
            case let .staffDetails(details): include(details.staffNumber, part: part)
            default: break
            }
        }
        for style in score.measureStyleDeclarations {
            if case let .number(staff) = style.content.staffSelection { include(staff, part: style.sourceMeasureID.partID) }
        }
        let printLayout = score.resolvedPrintLayout(primaryPartID: order.first)
        for system in [printLayout.defaults.system] + printLayout.measures.values.map(\.system) {
            for distance in system.staffDistances {
                if let part = distance.partID { include(distance.staffNumber, part: part) }
            }
        }
        for measure in printLayout.measures.values {
            if let numbering = measure.numbering { include(numbering.value.staffNumber, part: numbering.partID) }
        }

        // Check the mandatory payload before constructing any declaration range.
        // This is a provable rejection floor, not a promise that a later complete
        // score or bitmap allocation will fit. No musical count is truncated.
        var total = 0
        for part in order {
            let declared = counts[part] ?? 1
            let extra = (referenced[part] ?? []).lazy.filter { $0 < 1 || $0 > declared }.count
            let local = declared.addingReportingOverflow(extra)
            let combined = total.addingReportingOverflow(local.partialValue)
            guard !local.overflow, !combined.overflow, combined.partialValue < Int.max else {
                throw ScoreStaffLayoutPreparationError.storageSizeNotRepresentable
            }
            total = combined.partialValue
        }
        try Self.admitStorage(staffCount: total, ceiling: storageCeiling)

        var sourceNumbers: [String: [Int]] = [:]
        var displayed: [String: [Int: Int]] = [:]
        var scopes: [Int: ScoreEventScope] = [:]
        var next = 1
        for part in order {
            let count = counts[part] ?? 1
            // Referenced identifiers outside the declaration are sparse absent
            // staff states. They never declare all intervening staff numbers.
            let numbers = Array(1...count) + (referenced[part] ?? []).filter { $0 < 1 || $0 > count }.sorted()
            sourceNumbers[part] = numbers
            for staff in numbers {
                displayed[part, default: [:]][staff] = next
                scopes[next] = .init(partID: part, staff: staff, voice: nil)
                next += 1
            }
        }
        self.sourceStaffNumbers = sourceNumbers
        self.displayNumbers = displayed
        self.scopes = scopes
    }

    static func admitStorage(staffCount: Int, ceiling: UInt64) throws {
        let payload = MemoryLayout<Int>.stride
            + MemoryLayout<(Int, Int)>.stride
            + MemoryLayout<(Int, ScoreEventScope)>.stride
            + MemoryLayout<ScoreStaffLayout.StaffSpan>.stride
        let bytes = staffCount.multipliedReportingOverflow(by: payload)
        guard staffCount >= 0, !bytes.overflow else {
            throw ScoreStaffLayoutPreparationError.storageSizeNotRepresentable
        }
        guard UInt64(bytes.partialValue) <= ceiling else {
            throw ScoreStaffLayoutPreparationError.insufficientNativeMemory(
                minimumBytes: UInt64(bytes.partialValue), ceilingBytes: ceiling)
        }
    }

    /// Sample once at preparation. Drawing/export share the admitted result.
    static func nativeStorageCeiling() -> UInt64 {
        #if os(visionOS) && !targetEnvironment(simulator)
        // Apple's process limit is advisory and changes during the app lifetime.
        return UInt64(os_proc_available_memory())
        #else
        #if os(visionOS)
        let processCeiling = UInt64(os_proc_available_memory())
        if processCeiling > 0 { return processCeiling }
        #endif
        // A simulator may have no process limit report. Like macOS, physical RAM
        // is then only an upper rejection ceiling, not an allocation budget.
        return ProcessInfo.processInfo.physicalMemory
        #endif
    }

    func display(_ part: String, _ staff: Int) throws -> Int {
        guard let value = displayNumbers[part]?[staff] else {
            throw ScoreStaffLayoutPreparationError.unmappedScope(partID: part, staff: staff)
        }
        return value
    }

    func display(_ scope: MusicXMLScope) throws -> Int { try display(scope.partID, scope.staff ?? 1) }

    func singleDisplayStaff(in part: String) -> Int? {
        let numbers = displayedStaves(in: part)
        return numbers.count == 1 ? numbers.first : nil
    }

    func displayedStaves(in part: String) -> [Int] {
        (displayNumbers[part] ?? [:]).values.sorted()
    }
}
