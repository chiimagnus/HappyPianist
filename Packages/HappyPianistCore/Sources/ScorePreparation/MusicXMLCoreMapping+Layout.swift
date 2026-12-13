import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func measureStyle(_ value: MusicXMLMeasureStyleSpan, timeline: ScoreAttributeTimeline,
                             displayStaff: (String, Int) -> Int) -> ScoreMeasureStyleSpan {
        let kind: ScoreMeasureStyleSpan.Kind = switch value.kind {
        case let .multipleRest(count, symbols): .multipleRest(count: count, useSymbols: symbols)
        case let .measureRepeat(count, slashes): .measureRepeat(count: count, slashes: slashes)
        case let .beatRepeat(slashes, dots, written): .beatRepeat(slashes: slashes, useDots: dots, rhythm: written.map(rhythm))
        case let .slash(stems, dots, written): .slash(useStems: stems, useDots: dots, rhythm: written.map(rhythm))
        }
        return .init(declarationMeasureID: measureID(value.declarationMeasureID),
                     declarationOrdinal: value.declarationOrdinal, measure: measure(value.measure),
                     staff: displayStaff(value.measure.partID, value.staffNumber),
                     startTick: value.startTick, endTick: value.endTick, groupOffset: value.groupOffset,
                     kind: kind, excludedVoices: value.excludedVoices, style: style(value.style),
                     meter: timeline.meter(atTick: value.writtenTick,
                                           partID: value.measure.partID, staffNumber: value.staffNumber))
    }

    static func engravingLineRole(_ value: MusicXMLEngravingDefaults.LineRole) -> ScoreEngravingDefaults.LineRole? {
        switch value {
        case .staff: .staff; case .stem: .stem; case .wedge: .wedge; case .beam: .beam; case .ledger: .ledger
        case .lightBarline: .lightBarline; case .heavyBarline: .heavyBarline
        case .bracket: .bracket; case .enclosure: .enclosure; case .ending: .ending
        case .lyricExtension: .lyricExtension; case .tupletBracket: .tupletBracket
        case .tieMiddle: .tieMiddle; case .tieTip: .tieTip; case .slurMiddle: .slurMiddle; case .slurTip: .slurTip
        case .octaveShift: .octaveShift; case .dashes: .dashes; case .pedal: .pedal; case .other: nil
        }
    }

    static func engravingNoteSize(_ value: MusicXMLEngravingDefaults.NoteSizeRole) -> ScoreNoteSize? {
        switch value {
        case .full: .full; case .cue: .cue; case .grace: .grace; case .graceCue: .graceCue
        case .large: .large; case .other: nil
        }
    }

    static func engravingDistanceRole(_ value: MusicXMLEngravingDefaults.DistanceRole) -> ScoreEngravingDefaults.DistanceRole? {
        switch value { case .beam: .beam; case .hyphen: .hyphen; case .other: nil }
    }

    static func engravingGlyphRole(_ value: MusicXMLEngravingDefaults.GlyphRole) -> ScoreEngravingDefaults.GlyphRole? {
        switch value {
        case .fClef: .fClef; case .cClef: .cClef; case .gClefOctaveBelow: .gClefOctaveBelow
        case .quarterRest: .quarterRest
        case let .octaveShift(size, direction): .octave(size: size, direction: direction == .up ? .up : .down)
        case let .octaveContinuation(size): .octaveContinuation(size: size)
        case .other: nil
        }
    }

    static func engravingDefaults(_ value: MusicXMLEngravingDefaults) -> ScoreEngravingDefaults {
        .init(lineWidths: Dictionary(uniqueKeysWithValues: value.lineWidths.compactMap { role, width in
            engravingLineRole(role).map { ($0, width / 10) }
        }), noteSizes: Dictionary(uniqueKeysWithValues: value.noteSizes.compactMap { role, percent in
            engravingNoteSize(role).map { ($0, percent / 100) }
        }), distances: Dictionary(uniqueKeysWithValues: value.distances.compactMap { role, distance in
            engravingDistanceRole(role).map { ($0, distance / 10) }
        }), glyphs: Dictionary(uniqueKeysWithValues: value.glyphs.compactMap { role, glyph in
            engravingGlyphRole(role).map { ($0, glyph) }
        }), wordFont: style(value.wordFont), musicFont: style(value.musicFont),
        lyricStyles: value.lyricStyles.map { .init(verse: lyricVerse($0.verse), style: style($0.style)) })
    }

    static func page(_ value: MusicXMLPageLayout) -> ScorePrintLayout.Page {
        .init(width: value.width.map { $0 / 10 }, height: value.height.map { $0 / 10 },
              margins: Dictionary(uniqueKeysWithValues: value.margins.map { scope, margins in
                  let mapped: ScorePrintLayout.MarginScope = switch scope {
                  case .both: .both; case .odd: .odd; case .even: .even
                  }
                  return (mapped, .init(left: margins.left.map { $0 / 10 }, right: margins.right.map { $0 / 10 },
                                        top: margins.top.map { $0 / 10 }, bottom: margins.bottom.map { $0 / 10 }))
              }))
    }

    static func system(_ value: MusicXMLSystemLayout, displayStaff: (String, Int) -> Int) -> ScorePrintLayout.System {
        var distances: [Int: Double] = [:]
        for distance in value.staffDistances {
            let staff = distance.partID.map { displayStaff($0, distance.staffNumber) } ?? distance.staffNumber
            distances[staff] = distance.distance / 10
        }
        func divider(_ value: MusicXMLSystemLayout.Divider) -> ScorePrintLayout.Divider {
            .init(isVisible: value.isVisible, style: style(value.style))
        }
        return .init(leftMargin: value.leftMargin.map { $0 / 10 }, rightMargin: value.rightMargin.map { $0 / 10 },
                     distance: value.distance.map { $0 / 10 }, topDistance: value.topDistance.map { $0 / 10 },
                     staffDistances: distances, leftDivider: value.leftDivider.map(divider),
                     rightDivider: value.rightDivider.map(divider))
    }

    static func nameDisplay(_ value: MusicXMLNameDisplay) -> ScorePrintLayout.NameDisplay {
        .init(isVisible: value.isVisible, runs: value.runs.map {
            .init(text: $0.text, isAccidental: $0.kind == .accidentalText,
                  accidental: $0.accidental.flatMap(accidental), style: style($0.style))
        })
    }

    static func partLabel(_ value: MusicXMLPartNames, displayStaff: (String, Int) -> Int) -> ScorePrintLayout.PartLabel {
        .init(partID: value.partID,
              staffNumbers: Set([displayStaff(value.partID, 1), displayStaff(value.partID, 2)]).sorted(),
              name: value.name.map(nameDisplay), abbreviation: value.abbreviation.map(nameDisplay))
    }

    static func printLayout(_ source: MusicXMLScore, displayStaff: (String, Int) -> Int) -> ScorePrintLayout {
        let parts = Set(source.measures.map(\.partID))
        let order = source.partMetadata.map(\.partID) + parts.sorted()
        let primary = order.first { parts.contains($0) && displayStaff($0, 1) == 1 }
            ?? order.first { parts.contains($0) }
        let resolved = source.resolvedPrintLayout(primaryPartID: primary)
        let measures = resolved.measures.map { id, value in
            var mapped = ScorePrintLayout.Measure()
            mapped.width = value.width.map { $0 / 10 }
            mapped.distance = value.distance.map { $0 / 10 }
            mapped.label = value.label
            mapped.isImplicit = value.isImplicit
            mapped.newSystem = value.newSystem
            mapped.newPage = value.newPage
            mapped.blankPages = value.blankPages
            mapped.pageNumber = value.pageNumber
            mapped.page = page(value.page)
            mapped.system = system(value.system, displayStaff: displayStaff)
            mapped.numbering = value.numbering.map { declared in
                let numbering = declared.value
                let frequency: ScorePrintLayout.Numbering.Frequency = switch numbering.frequency {
                case .none: .none; case .measure: .measure; case .system: .system
                }
                return .init(frequency: frequency, staffNumber: displayStaff(declared.partID, numbering.staffNumber),
                             style: style(numbering.style), systemDisplay: numbering.systemDisplay.map(systemDisplay),
                             multipleRestAlways: numbering.multipleRestAlways, multipleRestRange: numbering.multipleRestRange)
            }
            mapped.partLabels = value.partLabels.map { partLabel($0, displayStaff: displayStaff) }.sorted {
                let a = $0.staffNumbers.first ?? 1, b = $1.staffNumbers.first ?? 1
                return a == b ? $0.partID < $1.partID : a < b
            }
            return (measureID(id), mapped)
        }
        return .init(millimeters: resolved.defaults.millimeters, tenths: resolved.defaults.tenths,
                     engraving: engravingDefaults(resolved.defaults.engraving), page: page(resolved.defaults.page),
                     system: system(resolved.defaults.system, displayStaff: displayStaff),
                     measures: Dictionary(uniqueKeysWithValues: measures))
    }

    static func staffDefinition(_ value: MusicXMLStaffDefinition) -> ScoreStaffLayout.Definition {
        .init(isPresent: value.isPresent, isVisible: value.isVisible, reservesSpace: value.reservesSpace,
              lineCount: value.lineCount, lineStyles: value.lineStyles.mapValues { value in
                  var appearance = line(value.appearance)
                  appearance.width = value.width
                  if value.hasWidth { appearance.declaredFields.insert(.width) }
                  return .init(appearance: appearance, isVisible: value.isVisible)
              }, kind: value.kind.map {
                  switch $0 {
                  case .regular: .regular; case .cue: .cue; case .ossia: .ossia
                  case .editorial: .editorial; case .alternate: .alternate
                  }
              }, staffSizePercent: value.staffSizePercent, notationSizePercent: value.notationSizePercent)
    }

    static func staffLayout(source: MusicXMLScore, performed: MusicXMLScore,
                            displayStaff: (String, Int) -> Int) throws -> ScoreStaffLayout {
        let timeline = try MusicXMLStaffLayoutTimeline(measures: source.measures,
            attributes: source.writtenAttributes, notes: source.notes, defaultStaffNumbers: [1, 2])
        var staves: [ScoreStaffLayout.StaffSpan] = []
        var groups: [ScoreStaffLayout.GroupSpan] = []
        for span in try timeline.performedSpans(measures: performed.measures) {
            let part = span.partID
            let supportedStaves = displayStaff(part, 1) == displayStaff(part, 2) ? [1] : [1, 2]
            for staff in supportedStaves {
                staves.append(.init(staffNumber: displayStaff(part, staff),
                    startTick: span.startTick, endTick: span.endTick,
                    definition: staffDefinition(span.definition(staff))))
            }
            if let symbol = span.symbol, let range = symbol.resolvedRange(staffCount: span.staffCount) {
                let top = displayStaff(part, range.lowerBound), bottom = displayStaff(part, range.upperBound)
                guard (1...2).contains(top), (1...2).contains(bottom) else { continue }
                let kind: ScoreStaffLayout.GroupSymbol.Kind = switch symbol.kind {
                case .none: .none; case .brace: .brace; case .line: .line; case .bracket: .bracket; case .square: .square
                }
                groups.append(.init(partID: part, startTick: span.startTick, endTick: span.endTick,
                    symbol: .init(kind: kind, topStaff: min(top, bottom), bottomStaff: max(top, bottom),
                                  style: style(symbol.style))))
            }
        }

        // Product display staves merge equal adjacent states after the SDK's actual visits.
        var compactStaves: [ScoreStaffLayout.StaffSpan] = []
        for staff in [1, 2] {
            let sorted = staves.filter { $0.staffNumber == staff }.sorted { $0.startTick < $1.startTick }
            var last: ScoreStaffLayout.StaffSpan?
            for span in sorted {
                if let previous = last, previous.endTick == span.startTick, previous.definition == span.definition {
                    last = .init(staffNumber: staff, startTick: previous.startTick, endTick: span.endTick,
                                 definition: span.definition)
                } else {
                    if let previous = last { compactStaves.append(previous) }
                    last = span
                }
            }
            if let last { compactStaves.append(last) }
        }
        var compactGroups: [ScoreStaffLayout.GroupSpan] = []
        for part in Set(groups.map(\.partID)).sorted() {
            let sorted = groups.filter { $0.partID == part }.sorted { $0.startTick < $1.startTick }
            for span in sorted {
                if let last = compactGroups.last, last.partID == part, last.endTick == span.startTick,
                   last.symbol == span.symbol {
                    compactGroups[compactGroups.count - 1] = .init(partID: part, startTick: last.startTick,
                        endTick: span.endTick, symbol: span.symbol)
                } else { compactGroups.append(span) }
            }
        }
        let changed = compactStaves.contains { $0.definition != .init() } || !compactGroups.isEmpty
        return changed ? .init(staffSpans: compactStaves, groupSpans: compactGroups) : .init()
    }
}
