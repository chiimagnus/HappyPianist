import MusicCore
import MusicXML

/// Interpret source printing instructions once. A printed system follows
/// written identity; rolling playback never treats a page break as a jump.
enum WrittenPrintLayoutProjection {
    static func make(source: MusicXMLScore, displayStaff: (String, Int) -> Int) -> ScorePrintLayout {
        let prints = source.writtenAttributes.filter { $0.element.name == "print" }
        let defaults = source.writtenDefaults
        let page = pageLayout(defaults?.children.first { $0.name == "page-layout" })
        let system = systemLayout(defaults?.children ?? [], displayStaff: { $0 })
        let scaling = defaults?.children.first { $0.name == "scaling" }
        let millimeters = scaling.flatMap { positive(number(child("millimeters", in: $0)?.text)) }
        let tenths = scaling.flatMap { positive(number(child("tenths", in: $0)?.text)) }
        guard !prints.isEmpty || !source.writtenMeasureAttributes.isEmpty
                || page != .init() || system != .init() else {
            return .init(millimeters: millimeters, tenths: tenths)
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
        for part in ([first].compactMap { $0 } + parts.keys.sorted().filter { $0 != first }) {
            var numbering: ScorePrintLayout.Numbering?
            var name: ScorePrintLayout.NameDisplay?
            var abbreviation: ScorePrintLayout.NameDisplay?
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
                    if let element = child("part-name-display", in: print) { name = nameDisplay(element) }
                    if let element = child("part-abbreviation-display", in: print) { abbreviation = nameDisplay(element) }
                }
                value.numbering = numbering ?? value.numbering
                value.partName = name ?? value.partName
                value.abbreviation = abbreviation ?? value.abbreviation
                result[id] = value
                if part == first { firstByTick[span.startTick] = value }
                else if var owner = firstByTick[span.startTick] {
                    owner.system.staffDistances.merge(value.system.staffDistances) { _, new in new }
                    firstByTick[span.startTick] = owner
                }
            }
        }
        // The paper renderer selects one representative of each simultaneous
        // measure, so all its identities must agree on system spacing.
        for span in source.measures {
            if let owner = firstByTick[span.startTick] {
                result[span.sourceMeasureID]?.system = owner.system
            }
        }
        return .init(millimeters: millimeters, tenths: tenths, page: page,
                     system: system, measures: result)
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

    private static func nameDisplay(_ element: MusicXMLWrittenElement) -> ScorePrintLayout.NameDisplay {
        .init(isVisible: element.attributes["print-object"] != "no",
            runs: element.children.compactMap { run in
                guard ["display-text", "accidental-text"].contains(run.name) else { return nil }
                return .init(text: run.text, isAccidental: run.name == "accidental-text", attributes: run.attributes)
            })
    }
}
