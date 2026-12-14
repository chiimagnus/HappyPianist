/// Measure-authored harmonic analysis. Identity never borrows a note or direction ordinal.
public struct MusicXMLHarmonicNotation: Equatable, Sendable {
    public enum Content: Equatable, Sendable { case harmony(MusicXMLHarmony), figuredBass(MusicXMLFiguredBass) }
    public enum Issue: Equatable, Sendable {
        case missingFollowingNote, unavailableNoteOccurrence, invalidDuration, invalidOffset, invalidStaff, unrepresentablePosition
    }
    public let sourceMeasureID: MusicXMLMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let followingSourceNoteOrdinal: Int
    public let content: Content
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool?
    public let hasUnsupportedVisibility: Bool
    public let staff: Int?
    public let offset: MusicXMLDecimalQuantity?
    public let editorial: MusicXMLEditorial?
    public let sourceElement: MusicXMLWrittenElement?
    public let sourceReference: MusicXMLSourceReference?
    public internal(set) var anchorNoteID: MusicXMLNoteID?
    public internal(set) var anchorOffsetTicks: Int
    public internal(set) var attachmentIssue: Issue?

    public init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int, offsetTicks: Int,
                followingSourceNoteOrdinal: Int = 0, content: Content, style: MusicXMLStyle = .init(),
                isPrintObjectVisible: Bool? = nil, hasUnsupportedVisibility: Bool = false,
                staff: Int? = nil, offset: MusicXMLDecimalQuantity? = nil, editorial: MusicXMLEditorial? = nil,
                sourceElement: MusicXMLWrittenElement? = nil, sourceReference: MusicXMLSourceReference? = nil,
                anchorNoteID: MusicXMLNoteID? = nil, anchorOffsetTicks: Int = 0, attachmentIssue: Issue? = nil) {
        self.sourceMeasureID = sourceMeasureID; self.sourceOrdinal = sourceOrdinal; self.offsetTicks = offsetTicks
        self.followingSourceNoteOrdinal = followingSourceNoteOrdinal; self.content = content; self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible; self.hasUnsupportedVisibility = hasUnsupportedVisibility
        self.staff = staff; self.offset = offset; self.editorial = editorial; self.sourceElement = sourceElement
        self.sourceReference = sourceReference; self.anchorNoteID = anchorNoteID
        self.anchorOffsetTicks = anchorOffsetTicks; self.attachmentIssue = attachmentIssue
    }
}


/// A paired figure line with genuine measure-declaration endpoints.
public struct MusicXMLFigureExtensionSpan: Equatable, Sendable {
    public struct Endpoint: Equatable, Sendable {
        public let measure: MusicXMLMeasureOccurrenceID
        public let declarationOrdinal: Int
        public let figureIndex: Int
    }
    public let figureIndex: Int
    public let endTick: Int
    /// Nil means the declaration's own duration, rather than an invented source element.
    public let end: Endpoint?
}

/// One actual measure visit and the SDK's resolved written anchor.
public struct MusicXMLHarmonicVisit: Equatable, Sendable {
    public let declaration: MusicXMLHarmonicNotation
    public let measure: MusicXMLMeasure
    public let tick: Int?
    public let musicalOriginTick: Int
    public let scope: MusicXMLScope
    public let anchorNoteID: MusicXMLNoteOccurrenceID?
    public let durationTicks: Int?
    public let effectiveKeySignature: MusicXMLKeySignature?
    public let issue: MusicXMLHarmonicNotation.Issue?
    /// Source-contiguous traversal epoch, used only to keep figure extensions apart at jumps.
    let epoch: Int
    public internal(set) var extensionSpans: [MusicXMLFigureExtensionSpan] = []
    public internal(set) var unresolvedExtensionIndices: [Int] = []
}

extension MusicXMLScore {
    public func resolvedHarmonicNotations() -> [MusicXMLHarmonicVisit] {
        let declarations = Dictionary(grouping: harmonicNotations, by: \.sourceMeasureID)
        let visitsByPart = Dictionary(grouping: measures, by: \.partID)
        let notesByID = Dictionary(grouping: notes.compactMap { note in note.sourceID.map { ($0, note) } }, by: { $0.0 })
        let converter = MusicXMLDirectionOffsetResolver(ticksPerQuarter: ticksPerQuarter)
        var result: [MusicXMLHarmonicVisit] = []
        for (part, visits) in visitsByPart.sorted(by: { $0.key < $1.key }) {
            var epoch = 0
            for (visitIndex, measure) in visits.enumerated() {
                if visitIndex > 0, (try? MusicXMLTickPosition.adding(visits[visitIndex - 1].sourceMeasureIndex, 1)) != measure.sourceMeasureIndex { epoch += 1 }
                for declaration in declarations[measure.sourceMeasureID] ?? [] {
                    let sourceTick = try? MusicXMLTickPosition.adding(measure.startTick, declaration.offsetTicks)
                    var tick = sourceTick
                    var musicalTick = sourceTick ?? measure.startTick
                    var scope = MusicXMLScope(partID: part, staff: declaration.staff)
                    var anchor: MusicXMLNoteOccurrenceID?
                    var duration: Int?
                    var issue = declaration.attachmentIssue
                    switch declaration.content {
                    case .harmony:
                        if let offset = declaration.offset {
                            if let units = offset.units,
                               let normalized = converter.offsetTicks(rawDivisions: units, divisions: offset.divisions.unitsPerQuarter) {
                                if declaration.style.position.defaultX == nil {
                                    tick = sourceTick.flatMap { try? MusicXMLTickPosition.adding($0, normalized) }
                                }
                            } else { issue = .invalidOffset; tick = nil }
                        }
                    case let .figuredBass(figures):
                        if let noteID = declaration.anchorNoteID {
                            var anchorVisit: MusicXMLMeasure?
                            for index in visitIndex..<visits.count {
                                let candidate = visits[index]
                                if index > visitIndex, (try? MusicXMLTickPosition.adding(visits[index - 1].sourceMeasureIndex, 1)) != candidate.sourceMeasureIndex { break }
                                if candidate.sourceMeasureIndex == noteID.sourceMeasureIndex {
                                    anchorVisit = candidate; break
                                }
                                if candidate.sourceMeasureIndex > noteID.sourceMeasureIndex { break }
                            }
                            if let anchorVisit {
                                // A parsed measure's visit ordinal and a note's occurrence ordinal are distinct.
                                // Bind the existing note instance in this actual visit; never manufacture its ID.
                                let matches = (notesByID[noteID] ?? []).map(\.1).filter {
                                    $0.tick >= anchorVisit.startTick && ($0.tick < anchorVisit.endTick
                                        || (anchorVisit.startTick == anchorVisit.endTick && $0.tick == anchorVisit.startTick))
                                }
                                if matches.count == 1, let note = matches.first, let id = note.performedID {
                                    anchor = id; scope = .init(partID: part, staff: note.staff, voice: note.voice)
                                    tick = try? MusicXMLTickPosition.adding(note.tick, declaration.anchorOffsetTicks)
                                    musicalTick = tick ?? note.tick
                                    if let declared = figures.duration {
                                        duration = declared.units.flatMap { units in
                                            units > 0 ? converter.offsetTicks(rawDivisions: units, divisions: declared.divisions.unitsPerQuarter) : nil
                                        }
                                        if duration == nil { issue = .invalidDuration }
                                    } else {
                                        duration = try? MusicXMLTickPosition.difference(max(0, note.durationTicks),
                                            min(max(0, note.durationTicks), max(0, declaration.anchorOffsetTicks)))
                                    }
                                } else { issue = .unavailableNoteOccurrence; tick = nil }
                            } else { issue = .unavailableNoteOccurrence; tick = nil }
                        } else { issue = issue ?? .missingFollowingNote; tick = nil }
                    }
                    if sourceTick == nil || (tick == nil && issue == nil) { issue = .unrepresentablePosition }
                    result.append(.init(declaration: declaration, measure: measure, tick: tick,
                        musicalOriginTick: musicalTick, scope: scope, anchorNoteID: anchor, durationTicks: duration,
                        effectiveKeySignature: tick.flatMap { keySignature(atTick: $0, partID: part, staffNumber: scope.staff)?.signature },
                        issue: issue, epoch: epoch))
                }
            }
        }
        return pairingFigureExtensions(result)
    }
}

private extension MusicXMLScore {
    struct FigureLane: Hashable {
        let part: String
        let staff: Int?
        let voice: Int?
        let row: Int
        let reference: [String]
        let epoch: Int
    }

    func pairingFigureExtensions(_ input: [MusicXMLHarmonicVisit]) -> [MusicXMLHarmonicVisit] {
        var visits = input
        var open: [FigureLane: Int] = [:]
        func references(_ editorial: MusicXMLEditorial?) -> [String] {
            guard let editorial else { return [] }
            return (editorial.inheritedLevels + [editorial.level].compactMap { $0 })
                .filter { $0.reference == true }.map(\.text)
        }
        func pair(_ start: Int, _ end: Int, row: Int) {
            guard let a = visits[start].tick, let b = visits[end].tick, a <= b else { return }
            visits[start].extensionSpans.append(.init(figureIndex: row, endTick: b,
                end: .init(measure: visits[end].measure.occurrenceID,
                    declarationOrdinal: visits[end].declaration.sourceOrdinal, figureIndex: row)))
            visits[start].unresolvedExtensionIndices.removeAll { $0 == row }
        }
        for index in visits.indices {
            let visit = visits[index]
            guard case let .figuredBass(value) = visit.declaration.content else { continue }
            let root = references(visit.declaration.editorial)
            let visible = visit.issue == nil && visit.tick != nil
                && visit.declaration.isPrintObjectVisible != false && !visit.declaration.hasUnsupportedVisibility
            for (row, figure) in value.figures.enumerated() {
                let lane = FigureLane(part: visit.scope.partID, staff: visit.scope.staff, voice: visit.scope.voice,
                    row: row, reference: root + references(figure.editorial), epoch: visit.epoch)
                if figure.extensionLine != nil { visits[index].unresolvedExtensionIndices.append(row) }
                guard visible, let role = figure.extensionLine?.role else {
                    open[lane] = nil
                    continue
                }
                switch role {
                case .start:
                    open[lane] = index
                case .continuation:
                    if let start = open[lane] { pair(start, index, row: row); open[lane] = index }
                case .stop:
                    if let start = open.removeValue(forKey: lane) {
                        pair(start, index, row: row)
                        visits[index].unresolvedExtensionIndices.removeAll { $0 == row }
                    }
                case .automatic:
                    open[lane] = nil
                    if let start = visit.tick, let duration = visit.durationTicks, duration > 0,
                       let end = try? MusicXMLTickPosition.adding(start, duration) {
                        visits[index].extensionSpans.append(.init(figureIndex: row, endTick: end, end: nil))
                        visits[index].unresolvedExtensionIndices.removeAll { $0 == row }
                    }
                }
            }
            open = open.filter { lane, _ in
                lane.part != visit.scope.partID || lane.staff != visit.scope.staff || lane.voice != visit.scope.voice
                    || (lane.epoch == visit.epoch && lane.row < value.figures.count)
            }
        }
        return visits
    }
}
