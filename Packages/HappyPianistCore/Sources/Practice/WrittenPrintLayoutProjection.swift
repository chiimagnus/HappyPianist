import MusicCore
import MusicXML

/// Interpret source printing instructions once. A printed system follows
/// written identity; rolling playback never treats a page break as a jump.
enum WrittenPrintLayoutProjection {
    static func make(source: MusicXMLScore, displayStaff: (String, Int) -> Int) -> ScorePrintLayout {
        let prints = source.writtenAttributes.filter { $0.element.name == "print" }
        let defaults = source.writtenDefaults
        let engraving = engravingDefaults(defaults)
        let page = pageLayout(defaults?.children.first { $0.name == "page-layout" })
        let system = systemLayout(defaults?.children ?? [], displayStaff: { $0 })
        let scaling = defaults?.children.first { $0.name == "scaling" }
        let millimeters = scaling.flatMap { positive(number(child("millimeters", in: $0)?.text)) }
        let tenths = scaling.flatMap { positive(number(child("tenths", in: $0)?.text)) }
        guard !prints.isEmpty || !source.writtenMeasureAttributes.isEmpty
                || page != .init() || system != .init()
                || source.partMetadata.contains(where: { !$0.writtenNames.isEmpty }) else {
            return .init(millimeters: millimeters, tenths: tenths, engraving: engraving)
        }

        let byMeasure = Dictionary(grouping: prints, by: \.sourceMeasureID)
        let parts = Dictionary(grouping: source.measures, by: \.partID)
        // The first visible part owns score-wide system/page preferences.
        // Split piano staves still carry their own staff-specific distances.
        let order = source.partMetadata.map(\.partID) + parts.keys.sorted()
        let first = order.first { parts[$0] != nil && displayStaff($0, 1) == 1 }
            ?? order.first { parts[$0] != nil }
        var result: [ScoreSourceMeasureID: ScorePrintLayout.Measure] = [:]
        var firstByTick: [Int: ScorePrintLayout.Measure] = [:]
        var labelsByTick: [Int: [ScorePrintLayout.PartLabel]] = [:]
        for part in ([first].compactMap { $0 } + parts.keys.sorted().filter { $0 != first }) {
            var numbering: ScorePrintLayout.Numbering?
            let names = source.partMetadata.first { $0.partID == part }?.writtenNames ?? []
            var label = ScorePrintLayout.PartLabel(partID: part,
                staffNumbers: Set([displayStaff(part, 1), displayStaff(part, 2)]).sorted(),
                name: headerName("part-name", in: names),
                abbreviation: headerName("part-abbreviation", in: names))
            for span in (parts[part] ?? []).sorted(by: { $0.sourceMeasureIndex < $1.sourceMeasureIndex }) {
                let id = span.sourceMeasureID
                let attributes = source.writtenMeasureAttributes[id] ?? [:]
                var value = part == first ? ScorePrintLayout.Measure() : (firstByTick[span.startTick] ?? .init())
                value.width = spaces(attributes["width"]).flatMap(positive) ?? value.width
                value.label = attributes["text"] ?? id.sourceNumberToken
                value.isImplicit = attributes["implicit"] == "yes"
                for declaration in (byMeasure[id] ?? []).sorted(by: { $0.sourceOrdinal < $1.sourceOrdinal }) {
                    let print = declaration.element
                    if part == first || firstByTick[span.startTick] == nil {
                        value.newPage = yesNo(print.attributes["new-page"]) ?? value.newPage
                        value.newSystem = yesNo(print.attributes["new-system"]) ?? value.newSystem
                        if value.newPage == true {
                            value.pageNumber = print.attributes["page-number"]
                            value.blankPages = print.attributes["blank-page"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
                        }
                        if let local = child("page-layout", in: print) {
                            value.page = pageLayout(local)
                        }
                        if let measure = child("measure-layout", in: print) {
                            value.distance = spaces(child("measure-distance", in: measure)?.text).flatMap(nonnegative)
                        }
                    }
                    let local = systemLayout(print.children, displayStaff: { displayStaff(part, $0) },
                                             legacySpacing: print.attributes["staff-spacing"])
                    if part == first || firstByTick[span.startTick] == nil {
                        value.system = value.system.overriding(local)
                    } else {
                        value.system.staffDistances.merge(local.staffDistances) { _, new in new }
                    }
                    if let element = child("measure-numbering", in: print),
                       let frequency = ScorePrintLayout.Numbering.Frequency(rawValue: element.text) {
                        let staff = element.attributes["staff"].flatMap(Int.init) ?? 1
                        numbering = .init(frequency: frequency, staffNumber: displayStaff(part, staff),
                                          attributes: element.attributes)
                    }
                    if let element = child("part-name-display", in: print) { label.name = nameDisplay(element) }
                    if let element = child("part-abbreviation-display", in: print) { label.abbreviation = nameDisplay(element) }
                }
                value.numbering = numbering ?? value.numbering
                labelsByTick[span.startTick, default: []].append(label)
                result[id] = value
                if part == first { firstByTick[span.startTick] = value }
                else if var owner = firstByTick[span.startTick] {
                    owner.system.staffDistances.merge(value.system.staffDistances) { _, new in new }
                    firstByTick[span.startTick] = owner
                }
            }
        }
        // Every simultaneous measure has the same system labels, regardless of
        // which part supplies the representative measure or where its bars end.
        var activeLabels: [String: ScorePrintLayout.PartLabel] = [:]
        let measuresByTick = Dictionary(grouping: source.measures, by: \.startTick)
        for tick in measuresByTick.keys.sorted() {
            for label in labelsByTick[tick] ?? [] { activeLabels[label.partID] = label }
            let labels = activeLabels.values.sorted {
                let lhs = $0.staffNumbers.first ?? 1
                let rhs = $1.staffNumbers.first ?? 1
                return lhs == rhs ? $0.partID < $1.partID : lhs < rhs
            }
            for span in measuresByTick[tick] ?? [] {
                if let owner = firstByTick[tick] { result[span.sourceMeasureID]?.system = owner.system }
                result[span.sourceMeasureID]?.partLabels = labels
            }
        }
        return .init(millimeters: millimeters, tenths: tenths, engraving: engraving, page: page,
                     system: system, measures: result)
    }

    private static func engravingDefaults(_ defaults: MusicXMLWrittenElement?) -> ScoreEngravingDefaults {
        var widths: [String: Double] = [:], sizes: [String: Double] = [:], distances: [String: Double] = [:]
        var glyphs: [String: String] = [:]
        for element in defaults.flatMap({ child("appearance", in: $0) })?.children ?? [] {
            guard let kind = element.attributes["type"], !kind.isEmpty else { continue }
            switch element.name {
            case "line-width":
                if let value = positive(spaces(element.text)) { widths[kind] = value }
            case "note-size":
                if let value = positive(number(element.text)) { sizes[kind] = value / 100 }
            case "distance":
                if let value = nonnegative(spaces(element.text)) { distances[kind] = value }
            case "glyph":
                if !element.text.isEmpty { glyphs[kind] = element.text }
            default: break
            }
        }
        return .init(lineWidths: widths, noteSizes: sizes, distances: distances, glyphs: glyphs,
                     wordFont: defaults.flatMap { child("word-font", in: $0) }?.attributes ?? [:],
                     musicFont: defaults.flatMap { child("music-font", in: $0) }?.attributes ?? [:],
                     lyricStyles: (defaults?.children ?? []).compactMap { element in
                         guard ["lyric-font", "lyric-language"].contains(element.name) else { return nil }
                         return .init(verse: .init(number: element.attributes["number"], name: element.attributes["name"]),
                             attributes: element.attributes.filter { !["number", "name"].contains($0.key) })
                     })
    }

    private static func child(_ name: String, in element: MusicXMLWrittenElement) -> MusicXMLWrittenElement? {
        element.children.first { $0.name == name }
    }

    private static func number(_ token: String?) -> Double? {
        token.flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil }
    }

    private static func positive(_ value: Double?) -> Double? {
        value.flatMap { $0 > 0 ? $0 : nil }
    }

    private static func nonnegative(_ value: Double?) -> Double? {
        value.flatMap { $0 >= 0 ? $0 : nil }
    }

    private static func spaces(_ token: String?) -> Double? { number(token).map { $0 / 10 } }

    private static func yesNo(_ token: String?) -> Bool? {
        switch token {
        case "yes": true
        case "no": false
        default: nil
        }
    }

    private static func pageLayout(_ element: MusicXMLWrittenElement?) -> ScorePrintLayout.Page {
        guard let element else { return .init() }
        var value = ScorePrintLayout.Page(width: positive(spaces(child("page-width", in: element)?.text)),
            height: positive(spaces(child("page-height", in: element)?.text)))
        for item in element.children where item.name == "page-margins" {
            guard let scope = ScorePrintLayout.MarginScope(rawValue: item.attributes["type"] ?? "both") else { continue }
            value.margins[scope] = .init(left: spaces(child("left-margin", in: item)?.text),
                right: spaces(child("right-margin", in: item)?.text), top: spaces(child("top-margin", in: item)?.text),
                bottom: spaces(child("bottom-margin", in: item)?.text))
        }
        return value
    }

    private static func systemLayout(_ children: [MusicXMLWrittenElement], displayStaff: (Int) -> Int,
                                     legacySpacing: String? = nil) -> ScorePrintLayout.System {
        var value = ScorePrintLayout.System()
        if let element = children.first(where: { $0.name == "system-layout" }) {
            if let margins = child("system-margins", in: element) {
                value.leftMargin = spaces(child("left-margin", in: margins)?.text)
                value.rightMargin = spaces(child("right-margin", in: margins)?.text)
            }
            value.distance = nonnegative(spaces(child("system-distance", in: element)?.text))
            value.topDistance = nonnegative(spaces(child("top-system-distance", in: element)?.text))
            if let dividers = child("system-dividers", in: element) {
                func divider(_ name: String) -> ScorePrintLayout.Divider? {
                    child(name, in: dividers).map {
                        .init(isVisible: $0.attributes["print-object"] != "no", attributes: $0.attributes)
                    }
                }
                value.leftDivider = divider("left-divider")
                value.rightDivider = divider("right-divider")
            }
        }
        if let spacing = nonnegative(spaces(legacySpacing)) { value.staffDistances[2] = spacing }
        for item in children where item.name == "staff-layout" {
            let staff = displayStaff(item.attributes["number"].flatMap(Int.init) ?? 1)
            if let distance = nonnegative(spaces(child("staff-distance", in: item)?.text)), staff > 1 {
                value.staffDistances[staff] = distance
            }
        }
        return value
    }

    private static func headerName(_ name: String, in elements: [MusicXMLWrittenElement]) -> ScorePrintLayout.NameDisplay? {
        if let display = elements.first(where: { $0.name == name + "-display" }) {
            return nameDisplay(display)
        }
        return elements.first(where: { $0.name == name }).map {
            .init(isVisible: $0.attributes["print-object"] != "no",
                runs: [.init(text: $0.text, isAccidental: false, attributes: $0.attributes)])
        }
    }

    private static func nameDisplay(_ element: MusicXMLWrittenElement) -> ScorePrintLayout.NameDisplay {
        .init(isVisible: element.attributes["print-object"] != "no",
            runs: element.children.compactMap { run in
                guard ["display-text", "accidental-text"].contains(run.name) else { return nil }
                return .init(text: run.text, isAccidental: run.name == "accidental-text", attributes: run.attributes)
            })
    }
}
