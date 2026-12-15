import CoreGraphics
import MusicCore

struct GrandStaffChordLayoutService {
    struct Note: Equatable {
        let id: String
        let staffNumber: Int
        let staffStep: Int
        let voice: Int
        let sourceStem: ScoreStem
        let noteTypeHasStem: Bool
        let noteheadInk: GrandStaffNoteheadInk?
        let noteheadEnclosures: [GrandStaffGlyphEnclosure]
        let accidentalBounds: GrandStaffGlyphBounds?
        let accidentalStyle: GrandStaffAccidentalStyle
        let dotCount: Int
        let dotAttributes: [ScoreWrittenStyle]
        let inheritedDotARGB: UInt32?
        let noteSize: ScoreNoteSize
        let musicSize: GrandStaffNoteMusicSize
        let ledgerStaffSteps: [Int]
        let isBodyVisible: Bool
        let dimensions: GrandStaffStaffGeometry.Dimensions
        let sourceLocation: ScoreSourceLocation?
        let isGrace: Bool

        init(
            id: String,
            staffNumber: Int,
            staffStep: Int,
            voice: Int,
            sourceStem: ScoreStem,
            noteTypeHasStem: Bool = true,
            noteheadInk: GrandStaffNoteheadInk? = .glyph(.noteheadBlack),
            noteheadEnclosures: [GrandStaffGlyphEnclosure] = [],
            accidentalBounds: GrandStaffGlyphBounds? = nil,
            accidentalStyle: GrandStaffAccidentalStyle = .init(),
            dotCount: Int = 0,
            dotAttributes: [ScoreWrittenStyle] = [],
            inheritedDotARGB: UInt32? = nil,
            noteSize: ScoreNoteSize = .full,
            musicSize: GrandStaffNoteMusicSize = .init(),
            ledgerStaffSteps: [Int] = [],
            isBodyVisible: Bool = true,
            dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
            sourceLocation: ScoreSourceLocation? = nil,
            isGrace: Bool = false
        ) {
            self.id = id
            self.staffNumber = staffNumber
            self.staffStep = staffStep
            self.voice = voice
            self.sourceStem = sourceStem
            self.noteTypeHasStem = noteTypeHasStem
            self.noteheadInk = noteheadInk
            self.noteheadEnclosures = noteheadEnclosures
            self.accidentalBounds = accidentalBounds
            self.accidentalStyle = accidentalStyle
            self.dotCount = dotCount
            self.dotAttributes = dotAttributes
            self.inheritedDotARGB = inheritedDotARGB
            self.noteSize = noteSize
            self.musicSize = musicSize
            self.ledgerStaffSteps = ledgerStaffSteps
            self.isBodyVisible = isBodyVisible
            self.dimensions = dimensions
            self.sourceLocation = sourceLocation
            self.isGrace = isGrace
        }
    }

    struct Chord: Equatable {
        let id: String
        let tick: Int
        let xPosition: Double
        let notes: [Note]
        var columnID: GrandStaffHorizontalSpacingService.RhythmicColumnID {
            .init(tick: tick, sourceLocation: notes.compactMap(\.sourceLocation).first,
                  graceChordID: notes.contains(where: \.isGrace) ? id : nil)
        }

        init(id: String, tick: Int, xPosition: Double = 0.5, notes: [Note]) {
            self.id = id
            self.tick = tick
            self.xPosition = xPosition
            self.notes = notes
        }
    }

    struct LedgerLine: Equatable {
        let id: String
        let tick: Int
        let xPosition: Double
        let staffNumber: Int
        let staffStep: Int
        let minXOffsetStaffSpaces: Double
        let maxXOffsetStaffSpaces: Double
        let sourceLocation: ScoreSourceLocation?
        let graceChordID: String?
    }

    struct Layout: Equatable {
        let chordID: String
        let noteSize: ScoreNoteSize
        let musicSizeRatio: Double?
        let direction: GrandStaffStemDirection
        let isStemVisible: Bool
        let noteheadXOffsets: [String: Double]
        let accidentalLayouts: [String: GrandStaffAccidentalLayout]
        let dotLayouts: [String: [GrandStaffAugmentationDot]]
        let stemStartItemID: String
        let stemEndItemID: String
        let stemXOffset: Double
        let oppositeStem: GrandStaffNotationStem?
    }

    struct Result: Equatable {
        let chords: [Layout]
        let ledgerLines: [LedgerLine]
    }

    struct StemGeometry: Equatable {
        let start: CGPoint
        let end: CGPoint
    }

    private struct Rect {
        let minX: Double
        let minY: Double
        let maxX: Double
        let maxY: Double

        func intersects(_ other: Rect) -> Bool {
            minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
        }
    }

    private struct PlacedNote {
        let staffNumber: Int
        let rect: Rect
    }

    private struct NotePlacement {
        let chordID: String
        let chordXPosition: Double
        let tick: Int
        let columnID: GrandStaffHorizontalSpacingService.RhythmicColumnID
        let note: Note
        let centerX: Double
        let rect: Rect
    }

    private struct PlacedMark {
        let rect: Rect
    }

    private struct LedgerKey: Hashable {
        let column: GrandStaffHorizontalSpacingService.RhythmicColumnID
        var tick: Int { column.tick }
        let staffNumber: Int
        let staffStep: Int
    }

    private struct ColumnStaffKey: Hashable {
        let column: GrandStaffHorizontalSpacingService.RhythmicColumnID
        var tick: Int { column.tick }
        let staffNumber: Int
    }

    private struct BaseLayout {
        let chord: Chord
        let noteSize: ScoreNoteSize
        let musicSizeRatio: Double?
        let direction: GrandStaffStemDirection
        let isStemVisible: Bool
        let noteheadXOffsets: [String: Double]
        let stemStartItemID: String
        let stemEndItemID: String
        let stemXOffset: Double
        let oppositeStem: GrandStaffNotationStem?
    }

    private let collisionStep = 1.15
    private let metrics: GrandStaffEngravingMetrics

    init(metrics: GrandStaffEngravingMetrics = GrandStaffEngravingMetrics()) {
        self.metrics = metrics
    }

    func makeLayout(chords: [Chord]) -> Result {
        // A hidden body may retain independently printed components, but cannot
        // participate in visible notehead collisions or determine a shared stem.
        let bodyChords = chords.compactMap { chord -> Chord? in
            let notes = chord.notes.filter(\.isBodyVisible)
            guard !notes.isEmpty else { return nil }
            return Chord(id: chord.id, tick: chord.tick, xPosition: chord.xPosition, notes: notes)
        }
        let bodyChordsByID = Dictionary(uniqueKeysWithValues: bodyChords.map { ($0.id, $0) })
        let sortedChords = chords.sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            let lhsVoice = (bodyChordsByID[lhs.id] ?? lhs).notes.map(\.voice).min() ?? 1
            let rhsVoice = (bodyChordsByID[rhs.id] ?? rhs).notes.map(\.voice).min() ?? 1
            if lhsVoice != rhsVoice { return lhsVoice < rhsVoice }
            return lhs.id < rhs.id
        }
        let chordsByColumn = Dictionary(grouping: bodyChords, by: \.columnID)
        var placedNotesByColumn: [GrandStaffHorizontalSpacingService.RhythmicColumnID: [PlacedNote]] = [:]
        var baseLayouts: [BaseLayout] = []
        baseLayouts.reserveCapacity(sortedChords.count)

        for chord in sortedChords where chord.notes.isEmpty == false {
            let bodyChord = bodyChordsByID[chord.id]
            let bodyNotes = bodyChord?.notes ?? []
            let referenceChord = bodyChord ?? chord
            let direction = resolvedDirection(for: referenceChord, among: chordsByColumn[chord.columnID] ?? [])
            let reference = referenceChord.notes.max {
                $0.musicSize.bodyScale(size: $0.noteSize, metrics: metrics)
                    < $1.musicSize.bodyScale(size: $1.noteSize, metrics: metrics)
            }
            let noteSize = reference?.noteSize ?? .full
            let musicSizeRatio = reference?.musicSize.note
            let chordScale = metrics.glyphScale(size: noteSize, musicSizeRatio: musicSizeRatio)
            let attachmentOffset = direction == .up ? 0.5 : -0.5
            let displacements = noteheadOffsets(for: bodyNotes, direction: direction, chordScale: chordScale)
            // Convert each note's column units into a common stem attachment.
            // A mixed-size chord shares one physical stem, not one scale.
            let internalOffsets = Dictionary(uniqueKeysWithValues: bodyNotes.map { note in
                let attachment = noteheadAttachmentOffset(note: note, direction: direction, chordScale: chordScale)
                return (note.id, (displacements[note.id] ?? 0) + attachment)
            })
            let collisionShift = bodyChord.map {
                resolvedCollisionShift(
                    chord: $0,
                    internalOffsets: internalOffsets,
                    chordScale: chordScale,
                    placedNotes: placedNotesByColumn[chord.columnID] ?? []
                )
            } ?? 0
            let offsets = Dictionary(uniqueKeysWithValues: chord.notes.map { note in
                let headScale = note.musicSize.headScale(size: note.noteSize, metrics: metrics)
                // A zero-size head has no local column unit; independently
                // sized components still use its finite rhythmic-column anchor.
                guard headScale > 0 else { return (note.id, 0.0) }
                let ratio = chordScale / headScale
                return (note.id, (internalOffsets[note.id] ?? 0) + collisionShift * ratio)
            })
            let highToLow = referenceChord.notes.sorted(by: isVisuallyHigher)
            guard let highest = highToLow.first, let lowest = highToLow.last else { continue }
            let start = direction == .up ? lowest : highest
            let end = direction == .up ? highest : lowest
            let isStemVisible = chordScale > 0 && !bodyNotes.contains { $0.sourceStem == .none } &&
                bodyNotes.allSatisfy(\.noteTypeHasStem) && bodyNotes.contains { $0.noteheadInk != nil }
            let oppositeStem: GrandStaffNotationStem?
            if isStemVisible, bodyNotes.contains(where: { $0.sourceStem == .double }) {
                let opposite: GrandStaffStemDirection = direction == .up ? .down : .up
                let side: Double = opposite == .up ? 0.5 : -0.5
                let ratio = end.musicSize.headScale(size: end.noteSize, metrics: metrics) / chordScale
                let x = ((offsets[end.id] ?? 0)
                    - noteheadAttachmentOffset(note: end, direction: opposite, chordScale: chordScale)) * ratio + side
                oppositeStem = GrandStaffNotationStem(direction: opposite, isVisible: true,
                    startItemID: end.id, endItemID: start.id, xOffset: x)
            } else {
                oppositeStem = nil
            }
            baseLayouts.append(BaseLayout(
                chord: chord,
                noteSize: noteSize,
                musicSizeRatio: musicSizeRatio,
                direction: direction,
                isStemVisible: isStemVisible,
                noteheadXOffsets: offsets,
                stemStartItemID: start.id,
                stemEndItemID: end.id,
                stemXOffset: collisionShift + attachmentOffset,
                oppositeStem: oppositeStem
            ))
            placedNotesByColumn[chord.columnID, default: []].append(contentsOf: bodyNotes.map {
                PlacedNote(
                    staffNumber: $0.staffNumber,
                    rect: noteheadRect(note: $0, xOffset: offsets[$0.id] ?? collisionShift)
                )
            })
        }

        let notePlacements = baseLayouts.flatMap(makeNotePlacements)
        let accidentalLayouts = layoutAccidentals(notePlacements: notePlacements.filter(\.note.isBodyVisible))
        let dotLayouts = dotLayouts(baseLayouts: baseLayouts, notePlacements: notePlacements)
        let ledgerLines = ledgerLines(notePlacements: notePlacements)
        let layouts = baseLayouts.map { base in
            Layout(
                chordID: base.chord.id,
                noteSize: base.noteSize,
                musicSizeRatio: base.musicSizeRatio,
                direction: base.direction,
                isStemVisible: base.isStemVisible,
                noteheadXOffsets: base.noteheadXOffsets,
                accidentalLayouts: accidentalLayouts[base.chord.id] ?? .init(),
                dotLayouts: dotLayouts[base.chord.id] ?? .init(),
                stemStartItemID: base.stemStartItemID,
                stemEndItemID: base.stemEndItemID,
                stemXOffset: base.stemXOffset,
                oppositeStem: base.oppositeStem
            )
        }
        return Result(chords: layouts, ledgerLines: ledgerLines)
    }

    func stemGeometry(
        stem: GrandStaffNotationStem,
        chordX: CGFloat,
        noteheadWidth: CGFloat,
        stemLength: CGFloat,
        lineSpacing: CGFloat,
        staffTopY: (Int) -> CGFloat,
        noteCentersByID: [String: CGPoint]
    ) -> StemGeometry? {
        guard let startCenter = noteCentersByID[stem.startItemID],
              let endCenter = noteCentersByID[stem.endItemID], lineSpacing.isFinite, lineSpacing > 0
        else { return nil }
        let x = chordX + stem.xOffset * noteheadWidth
        let automaticY = endCenter.y + (stem.direction == .up ? -stemLength : stemLength)
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([Double(x / lineSpacing),
            Double(startCenter.y / lineSpacing), Double(automaticY / lineSpacing)]) else { return nil }
        guard let written = stem.written, written.position != nil else {
            return StemGeometry(start: CGPoint(x: x, y: startCenter.y), end: CGPoint(x: x, y: automaticY))
        }
        let endX = chordX + written.tipX(automatic: (x - chordX) / lineSpacing) * lineSpacing
        let endY = -written.tipY(automatic: -automaticY / lineSpacing,
            noteCenter: -endCenter.y / lineSpacing, staffTop: -staffTopY(written.staffNumber) / lineSpacing,
            direction: stem.direction) * lineSpacing
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([Double(endX / lineSpacing),
            Double(endY / lineSpacing), Double((endX - x) / lineSpacing),
            Double((endY - startCenter.y) / lineSpacing)]) else { return nil }
        return StemGeometry(start: CGPoint(x: x, y: startCenter.y), end: CGPoint(x: endX, y: endY))
    }

    private func makeNotePlacements(base: BaseLayout) -> [NotePlacement] {
        base.chord.notes.map { note in
            let centerX = noteheadCenterX(note: note, xOffset: base.noteheadXOffsets[note.id] ?? 0)
            return NotePlacement(
                chordID: base.chord.id,
                chordXPosition: base.chord.xPosition,
                tick: base.chord.tick,
                columnID: base.chord.columnID,
                note: note,
                centerX: centerX,
                rect: noteheadRect(note: note, centerX: centerX)
            )
        }
    }

    private func layoutAccidentals(notePlacements: [NotePlacement]) -> [String: [String: GrandStaffAccidentalLayout]] {
        var result: [String: [String: GrandStaffAccidentalLayout]] = [:]
        let groups = Dictionary(grouping: notePlacements) {
            ColumnStaffKey(column: $0.columnID, staffNumber: $0.note.staffNumber)
        }
        let sortedKeys = groups.keys.sorted {
            $0.tick == $1.tick ? $0.staffNumber < $1.staffNumber : $0.tick < $1.tick
        }
        for key in sortedKeys {
            let groupNotes = groups[key] ?? []
            let accidentalPlacements = groupNotes.filter { $0.note.accidentalBounds != nil }.sorted {
                if $0.note.staffStep != $1.note.staffStep { return $0.note.staffStep > $1.note.staffStep }
                if $0.note.voice != $1.note.voice { return $0.note.voice < $1.note.voice }
                return $0.note.id < $1.note.id
            }
            let maximumWidth = accidentalPlacements.compactMap { placement in
                placement.note.accidentalBounds.map {
                    $0.width * placement.note.accidentalStyle.scale(noteSize: placement.note.noteSize, metrics: metrics, inheritedMusicSize: placement.note.musicSize.note)
                }
            }.max() ?? 0
            let baseRight = (groupNotes.map(\.rect.minX).min() ?? 0) - metrics.accidentalNoteheadGap
            var placedMarks: [Rect] = []

            // Reserve explicit horizontal origins before solving automatic columns.
            let fixed = accidentalPlacements.filter { $0.note.accidentalStyle.position?.defaultX != nil }
            let automatic = accidentalPlacements.filter { $0.note.accidentalStyle.position?.defaultX == nil }
            for placement in fixed + automatic {
                guard let bounds = placement.note.accidentalBounds else { continue }
                let style = placement.note.accidentalStyle
                let scale = style.scale(noteSize: placement.note.noteSize, metrics: metrics, inheritedMusicSize: placement.note.musicSize.note)
                let dimensions = placement.note.dimensions
                let centerY = dimensions.localY(style.position, automaticStep: placement.note.staffStep)
                let fixedX = style.position?.defaultX != nil
                let hasWrittenGeometry = style.position != nil || style.musicSizeRatio != nil
                    || placement.note.musicSize.note != nil || metrics.musicSizeRatio != 1
                    || scale != metrics.noteSizeRatio(placement.note.noteSize) || dimensions != .standard
                // At most two candidate columns intersect any already placed rectangle:
                // their width is bounded by maximumWidth and their stride exceeds it.
                for column in 0 ... (fixedX ? 0 : placedMarks.count * 2 + 1) {
                    let right = baseRight - Double(column) * (maximumWidth + metrics.accidentalColumnGap)
                    let automaticX = right - bounds.maxX * scale
                    let centerX = dimensions.localX(style.position, automatic: automaticX, origin: placement.rect.minX)
                    let layout = GrandStaffAccidentalLayout(x: centerX, y: centerY, scale: scale,
                        glyphBounds: bounds, hasWrittenGeometry: hasWrittenGeometry)
                    guard GrandStaffStaffGeometry.Dimensions.canRepresent([
                        layout.bounds.minX, layout.bounds.maxX, layout.bounds.minY, layout.bounds.maxY,
                        layout.bounds.width, layout.bounds.height].map(dimensions.globalInk)) else { break }
                    let rect = Rect(minX: layout.bounds.minX, minY: layout.bounds.minY,
                        maxX: layout.bounds.maxX, maxY: layout.bounds.maxY)
                    if fixedX || !placedMarks.contains(where: { $0.intersects(rect) }) {
                        result[placement.chordID, default: [:]][placement.note.id] = layout
                        placedMarks.append(rect)
                        break
                    }
                }
            }
        }
        return result
    }

    private func dotLayouts(
        baseLayouts: [BaseLayout],
        notePlacements: [NotePlacement]
    ) -> [String: [String: [GrandStaffAugmentationDot]]] {
        let directionByChordID = Dictionary(uniqueKeysWithValues: baseLayouts.map { ($0.chord.id, $0.direction) })
        var result: [String: [String: [GrandStaffAugmentationDot]]] = [:]
        let groups = Dictionary(grouping: notePlacements) {
            ColumnStaffKey(column: $0.columnID, staffNumber: $0.note.staffNumber)
        }
        let sortedKeys = groups.keys.sorted {
            $0.tick == $1.tick ? $0.staffNumber < $1.staffNumber : $0.tick < $1.tick
        }
        for key in sortedKeys {
            let groupNotes = groups[key] ?? []
            let dottedNotes = groupNotes.filter { $0.note.dotCount > 0 }.sorted {
                if $0.note.voice != $1.note.voice { return $0.note.voice < $1.note.voice }
                if $0.note.staffStep != $1.note.staffStep { return $0.note.staffStep < $1.note.staffStep }
                return $0.note.id < $1.note.id
            }
            let rightmostNote = groupNotes.filter { $0.note.isBodyVisible || $0.note.dotCount > 0 }
                .map(\.rect.maxX).max() ?? 0
            var placedDots: [PlacedMark] = []

            for placement in dottedNotes {
                let sizeScale = metrics.noteSizeRatio(placement.note.noteSize)
                let direction = directionByChordID[placement.chordID] ?? .up
                let verticalDirection = direction == .up ? 1 : -1
                let initialStep = placement.note.staffStep.isMultiple(of: 2)
                    ? placement.note.staffStep + verticalDirection
                    : placement.note.staffStep
                let lastAttempt = placedDots.count + 1
                for attempt in 0 ... lastAttempt {
                    let automaticStep = initialStep + attempt * 2 * verticalDirection
                    let dots = GrandStaffAugmentationDot.layout(
                        count: placement.note.dotCount, attributes: placement.note.dotAttributes,
                        staffStep: placement.note.staffStep, automaticStep: automaticStep,
                        referenceLeft: placement.rect.minX, referenceRight: rightmostNote,
                        noteSizeScale: sizeScale, metrics: metrics, inheritedMusicSize: placement.note.musicSize.note,
                        inheritedARGB: placement.note.inheritedDotARGB,
                        dimensions: placement.note.dimensions
                    )
                    let bounds = dots.compactMap { $0.inkBounds(metrics: metrics) }
                    guard let minX = bounds.map(\.minX).min(), let minY = bounds.map(\.minY).min(),
                          let maxX = bounds.map(\.maxX).max(), let maxY = bounds.map(\.maxY).max()
                    else { break }
                    let rect = Rect(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
                    // Explicit source positions are not discarded when automatic
                    // collision avoidance cannot move them.
                    if !placedDots.contains(where: { $0.rect.intersects(rect) }) || attempt == lastAttempt {
                        result[placement.chordID, default: [:]][placement.note.id] = dots
                        placedDots.append(PlacedMark(rect: rect))
                        break
                    }
                }
            }
        }
        return result
    }

    private func ledgerLines(notePlacements: [NotePlacement]) -> [LedgerLine] {
        var segments: [LedgerKey: (xPosition: Double, minX: Double, maxX: Double, source: ScoreSourceLocation?)] = [:]
        for placement in notePlacements {
            guard placement.note.musicSize.bodyScale(size: placement.note.noteSize, metrics: metrics) > 0 else { continue }
            let bounds = placement.note.noteheadInk?.baseBounds(metrics: metrics.withMusicSizeRatio(placement.note.musicSize.headOverride),
                staffStep: placement.note.staffStep, noteSize: placement.note.noteSize) ?? metrics.noteheadViewportBounds
            let scale = placement.note.musicSize.headScale(size: placement.note.noteSize, metrics: metrics)
            for staffStep in placement.note.ledgerStaffSteps {
                let key = LedgerKey(
                    column: placement.columnID,
                    staffNumber: placement.note.staffNumber,
                    staffStep: staffStep
                )
                let minX = placement.centerX + bounds.minX * scale - metrics.ledgerLineExtension
                let maxX = placement.centerX + bounds.maxX * scale + metrics.ledgerLineExtension
                if let existing = segments[key] {
                    segments[key] = (
                        xPosition: existing.xPosition,
                        minX: min(existing.minX, minX),
                        maxX: max(existing.maxX, maxX),
                        source: existing.source
                    )
                } else {
                    segments[key] = (placement.chordXPosition, minX, maxX, placement.note.sourceLocation)
                }
            }
        }
        return segments.keys.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if $0.staffNumber != $1.staffNumber { return $0.staffNumber < $1.staffNumber }
            return $0.staffStep < $1.staffStep
        }.compactMap { key in
            guard let segment = segments[key] else { return nil }
            return LedgerLine(
                id: "ledger-\(key.tick)-\(key.staffNumber)-\(key.staffStep)"
                    + (segments.keys.filter { $0.tick == key.tick && $0.staffNumber == key.staffNumber && $0.staffStep == key.staffStep }.count > 1
                        ? "-\(key.column.measureOccurrence.map(String.init) ?? "manual")-\(key.column.graceChordID ?? "ordinary")" : ""),
                tick: key.tick,
                xPosition: segment.xPosition,
                staffNumber: key.staffNumber,
                staffStep: key.staffStep,
                minXOffsetStaffSpaces: segment.minX,
                maxXOffsetStaffSpaces: segment.maxX,
                sourceLocation: segment.source,
                graceChordID: key.column.graceChordID
            )
        }
    }

    private func resolvedDirection(for chord: Chord, among chords: [Chord]) -> GrandStaffStemDirection {
        for note in chord.notes.sorted(by: { $0.id < $1.id }) {
            switch note.sourceStem {
            case .up: return .up
            case .down: return .down
            default: continue
            }
        }

        let occupiedStaves = Set(chord.notes.map(\.staffNumber))
        let voicesAtTick = Set(chords.lazy
            .filter { candidate in
                candidate.tick == chord.tick &&
                    occupiedStaves.isDisjoint(with: candidate.notes.map(\.staffNumber)) == false
            }
            .flatMap { $0.notes.map(\.voice) })
        let voice = chord.notes.map(\.voice).min() ?? 1
        if voicesAtTick.count > 1 {
            // ponytail: conventional four-voice parity; add explicit voice roles if >4-voice engraving matters.
            return voice.isMultiple(of: 2) ? .down : .up
        }

        let averageStaffStep = chord.notes.map { Double($0.staffStep - $0.dimensions.centerStep) }.reduce(0, +)
            / Double(max(1, chord.notes.count))
        return averageStaffStep >= 0 ? .down : .up
    }

    private func noteheadOffsets(
        for notes: [Note],
        direction: GrandStaffStemDirection,
        chordScale: Double
    ) -> [String: Double] {
        var offsets: [String: Double] = [:]
        for staffNotes in Dictionary(grouping: notes, by: \.staffNumber).values {
            let ordered = staffNotes.sorted { lhs, rhs in
                if lhs.staffStep != rhs.staffStep {
                    return direction == .up
                        ? lhs.staffStep < rhs.staffStep
                        : lhs.staffStep > rhs.staffStep
                }
                return lhs.id < rhs.id
            }
            if ordered.contains(where: { note in
                if note.dimensions.staffScale != note.dimensions.inkScale || metrics.musicSizeRatio != 1
                    || note.musicSize.headOverride != nil { return true }
                if note.noteheadInk?.measuredBodyBounds != nil { return true }
                if case .text = note.noteheadInk { return true }
                return note.noteheadInk?.isCluster == true
            }) {
                offsets.merge(measuredNoteheadOffsets(ordered, direction: direction, chordScale: chordScale)) { _, new in new }
                continue
            }
            var previousStep: Int?
            var displaced = false
            for note in ordered {
                if let previousStep, abs(note.staffStep - previousStep) <= 1 {
                    displaced.toggle()
                } else {
                    displaced = false
                }
                offsets[note.id] = displaced ? (direction == .up ? 1 : -1) : 0
                previousStep = note.staffStep
            }
        }
        return offsets
    }

    private func noteheadAttachmentOffset(note: Note, direction: GrandStaffStemDirection, chordScale: Double) -> Double {
        let sign: Double = direction == .up ? 1 : -1
        let headScale = note.musicSize.headScale(size: note.noteSize, metrics: metrics)
        guard headScale > 0 else { return 0 }
        let ratio = chordScale / headScale
        if let bounds = note.noteheadInk?.measuredBodyBounds {
            let edge = direction == .up ? bounds.maxX : bounds.minX
            return sign * 0.5 * ratio - edge / metrics.noteheadColumnWidth
        }
        return sign * 0.5 * (ratio - 1)
    }

    /// Ordinary second displacement is insufficient for spanning or widened heads.
    private func measuredNoteheadOffsets(
        _ ordered: [Note], direction: GrandStaffStemDirection, chordScale: Double
    ) -> [String: Double] {
        var offsets: [String: Double] = [:]
        var placed: [Rect] = []
        var clusterOffsets: [String: Double] = [:]
        let sign: Double = direction == .up ? 1 : -1
        for note in ordered {
            let owner = note.noteheadInk?.clusterSpan?.ownerID
            if let owner, let offset = clusterOffsets[owner] {
                offsets[note.id] = offset
                continue
            }
            let attachment = noteheadAttachmentOffset(note: note, direction: direction, chordScale: chordScale)
            let firstDisplacement: Double
            if case let .text(ink) = note.noteheadInk {
                firstDisplacement = max(1, ink.bounds.width / metrics.noteheadColumnWidth)
            } else if let bounds = note.noteheadInk?.measuredBodyBounds {
                firstDisplacement = max(1, bounds.width / metrics.noteheadColumnWidth)
            } else {
                firstDisplacement = 1
            }
            var offset = 0.0
            var rect = noteheadRect(note: note, xOffset: attachment)
            while placed.contains(where: { $0.intersects(rect) }) {
                offset += sign * (offset == 0 ? firstDisplacement : 1)
                rect = noteheadRect(note: note, xOffset: offset + attachment)
            }
            offsets[note.id] = offset
            if let owner { clusterOffsets[owner] = offset }
            placed.append(rect)
        }
        return offsets
    }

    private func resolvedCollisionShift(
        chord: Chord,
        internalOffsets: [String: Double],
        chordScale: Double,
        placedNotes: [PlacedNote]
    ) -> Double {
        guard placedNotes.isEmpty == false else { return 0 }

        for distance in 0 ... placedNotes.count + 1 {
            let candidates = distance == 0
                ? [0.0]
                : [Double(distance) * collisionStep, -Double(distance) * collisionStep]
            if let shift = candidates.first(where: { candidate in
                chord.notes.allSatisfy { note in
                    let headScale = note.musicSize.headScale(size: note.noteSize, metrics: metrics)
                    guard headScale > 0 else { return true }
                    let rect = noteheadRect(
                        note: note,
                        xOffset: (internalOffsets[note.id] ?? 0)
                            + candidate * chordScale / headScale
                    )
                    return placedNotes.allSatisfy { placed in
                        placed.staffNumber != note.staffNumber || placed.rect.intersects(rect) == false
                    }
                }
            }) {
                return shift
            }
        }
        return Double(placedNotes.count + 2) * collisionStep
    }

    private func noteheadCenterX(note: Note, xOffset: Double) -> Double {
        xOffset * metrics.noteheadColumnWidth * note.musicSize.headScale(size: note.noteSize, metrics: metrics)
    }

    private func noteheadRect(note: Note, xOffset: Double) -> Rect {
        noteheadRect(note: note, centerX: noteheadCenterX(note: note, xOffset: xOffset))
    }

    private func noteheadRect(note: Note, centerX: Double) -> Rect {
        // ponytail: unknown glyphs reserve one neutral notehead box; add a real token before changing visible engraving.
        let bounds = note.noteheadInk?.bounds(metrics: metrics.withMusicSizeRatio(note.musicSize.headOverride), staffStep: note.staffStep,
            noteSize: note.noteSize, enclosures: note.noteheadEnclosures) ?? metrics.noteheadViewportBounds
        let scale = note.musicSize.headScale(size: note.noteSize, metrics: metrics)
        let centerY = note.dimensions.localInk(note.dimensions.baseline(note.staffStep))
        return Rect(
            minX: centerX + bounds.minX * scale,
            minY: centerY + bounds.minY * scale,
            maxX: centerX + bounds.maxX * scale,
            maxY: centerY + bounds.maxY * scale
        )
    }

    private func isVisuallyHigher(_ lhs: Note, _ rhs: Note) -> Bool {
        if lhs.staffNumber != rhs.staffNumber { return lhs.staffNumber < rhs.staffNumber }
        if lhs.staffStep != rhs.staffStep { return lhs.staffStep > rhs.staffStep }
        return lhs.id < rhs.id
    }
}
