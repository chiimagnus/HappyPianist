import Foundation

public enum MusicXMLSystemDisplay: String, Equatable, Sendable {
    case onlyTop = "only-top", alsoTop = "also-top", onlyBottom = "only-bottom", alsoBottom = "also-bottom"
}

/// Page and system dimensions retain MusicXML tenths, before display conversion.
public struct MusicXMLPageLayout: Equatable, Sendable {
    public enum MarginScope: String, Sendable { case both, odd, even }
    public struct Margins: Equatable, Sendable {
        public var left: Double?
        public var right: Double?
        public var top: Double?
        public var bottom: Double?
        public init(left: Double? = nil, right: Double? = nil, top: Double? = nil, bottom: Double? = nil) {
            self.left = left; self.right = right; self.top = top; self.bottom = bottom
        }
    }
    public var width: Double?
    public var height: Double?
    public var margins: [MarginScope: Margins]
    public init(width: Double? = nil, height: Double? = nil, margins: [MarginScope: Margins] = [:]) {
        self.width = width; self.height = height; self.margins = margins
    }
}

/// Nil partID is a score-wide staff coordinate; a part ID retains source staff scope.
public struct MusicXMLStaffDistance: Equatable, Sendable {
    public let partID: String?
    public let staffNumber: Int
    public let distance: Double
    public init(partID: String?, staffNumber: Int, distance: Double) {
        self.partID = partID; self.staffNumber = staffNumber; self.distance = distance
    }
}

public struct MusicXMLSystemLayout: Equatable, Sendable {
    public struct Divider: Equatable, Sendable {
        public let isVisible: Bool
        public let style: MusicXMLStyle
        public init(isVisible: Bool, style: MusicXMLStyle = .init()) {
            self.isVisible = isVisible; self.style = style
        }
    }
    public var leftMargin: Double?
    public var rightMargin: Double?
    public var distance: Double?
    public var topDistance: Double?
    public var staffDistances: [MusicXMLStaffDistance]
    public var leftDivider: Divider?
    public var rightDivider: Divider?
    public init(leftMargin: Double? = nil, rightMargin: Double? = nil,
                distance: Double? = nil, topDistance: Double? = nil,
                staffDistances: [MusicXMLStaffDistance] = [], leftDivider: Divider? = nil, rightDivider: Divider? = nil) {
        self.leftMargin = leftMargin; self.rightMargin = rightMargin
        self.distance = distance; self.topDistance = topDistance
        self.staffDistances = staffDistances; self.leftDivider = leftDivider; self.rightDivider = rightDivider
    }

    public func overriding(_ other: Self) -> Self {
        .init(leftMargin: other.leftMargin ?? leftMargin, rightMargin: other.rightMargin ?? rightMargin,
            distance: other.distance ?? distance, topDistance: other.topDistance ?? topDistance,
            staffDistances: Self.overlayDistances(staffDistances, with: other.staffDistances),
            leftDivider: other.leftDivider ?? leftDivider, rightDivider: other.rightDivider ?? rightDivider)
    }

    mutating func mergeStaffDistances(_ values: [MusicXMLStaffDistance]) {
        staffDistances = Self.overlayDistances(staffDistances, with: values)
    }

    private struct StaffKey: Hashable { let partID: String?; let number: Int }
    private static func overlayDistances(_ original: [MusicXMLStaffDistance], with replacement: [MusicXMLStaffDistance]) -> [MusicXMLStaffDistance] {
        let sequence = original + replacement
        var last: [StaffKey: Int] = [:]
        for (index, value) in sequence.enumerated() {
            last[.init(partID: value.partID, number: value.staffNumber)] = index
        }
        return sequence.enumerated().compactMap { index, value in
            last[.init(partID: value.partID, number: value.staffNumber)] == index ? value : nil
        }
    }
}

public struct MusicXMLEngravingDefaults: Equatable, Sendable {
    public enum LineRole: Hashable, Sendable {
        case staff, stem, wedge, beam, ledger, lightBarline, heavyBarline, bracket, enclosure, ending
        case lyricExtension, tupletBracket, tieMiddle, tieTip, slurMiddle, slurTip, octaveShift, dashes, pedal
        case other(String)
        init(_ token: String) {
            switch token {
            case "staff": self = .staff; case "stem": self = .stem; case "wedge": self = .wedge
            case "beam": self = .beam; case "leger": self = .ledger
            case "light barline": self = .lightBarline; case "heavy barline": self = .heavyBarline
            case "bracket": self = .bracket; case "enclosure": self = .enclosure; case "ending": self = .ending
            case "extend": self = .lyricExtension; case "tuplet bracket": self = .tupletBracket
            case "tie middle": self = .tieMiddle; case "tie tip": self = .tieTip
            case "slur middle": self = .slurMiddle; case "slur tip": self = .slurTip
            case "octave shift": self = .octaveShift; case "dashes": self = .dashes; case "pedal": self = .pedal
            default: self = .other(token)
            }
        }
    }
    public enum DistanceRole: Hashable, Sendable {
        case beam, hyphen, other(String)
        init(_ token: String) {
            switch token { case "beam": self = .beam; case "hyphen": self = .hyphen; default: self = .other(token) }
        }
    }
    public enum NoteSizeRole: Hashable, Sendable {
        case full, cue, grace, graceCue, large, other(String)
        init(_ token: String) {
            switch token {
            case "full": self = .full; case "cue": self = .cue; case "grace": self = .grace
            case "grace-cue": self = .graceCue; case "large": self = .large; default: self = .other(token)
            }
        }
    }
    public enum GlyphRole: Hashable, Sendable {
        case fClef, cClef, gClefOctaveBelow, quarterRest
        case octaveShift(size: Int, direction: MusicXMLOctaveDirection)
        case octaveContinuation(size: Int)
        case other(String)
        init(_ token: String) {
            switch token {
            case "f-clef": self = .fClef; case "c-clef": self = .cClef
            case "g-clef-ottava-bassa": self = .gClefOctaveBelow; case "quarter-rest": self = .quarterRest
            case "octave-shift-up-8": self = .octaveShift(size: 8, direction: .up)
            case "octave-shift-down-8": self = .octaveShift(size: 8, direction: .down)
            case "octave-shift-up-15": self = .octaveShift(size: 15, direction: .up)
            case "octave-shift-down-15": self = .octaveShift(size: 15, direction: .down)
            case "octave-shift-up-22": self = .octaveShift(size: 22, direction: .up)
            case "octave-shift-down-22": self = .octaveShift(size: 22, direction: .down)
            case "octave-shift-continue-8": self = .octaveContinuation(size: 8)
            case "octave-shift-continue-15": self = .octaveContinuation(size: 15)
            case "octave-shift-continue-22": self = .octaveContinuation(size: 22)
            default: self = .other(token)
            }
        }
    }
    public struct LyricStyle: Equatable, Sendable {
        public let verse: MusicXMLWrittenLyric.Verse
        public let style: MusicXMLStyle
        public init(verse: MusicXMLWrittenLyric.Verse, style: MusicXMLStyle) {
            self.verse = verse; self.style = style
        }
    }
    public var lineWidths: [LineRole: Double]
    /// Percentages, not pre-scaled display ratios.
    public var noteSizes: [NoteSizeRole: Double]
    public var distances: [DistanceRole: Double]
    public var glyphs: [GlyphRole: String]
    public var wordFont: MusicXMLStyle
    public var musicFont: MusicXMLStyle
    public var lyricStyles: [LyricStyle]
    public init(lineWidths: [LineRole: Double] = [:], noteSizes: [NoteSizeRole: Double] = [:],
                distances: [DistanceRole: Double] = [:], glyphs: [GlyphRole: String] = [:],
                wordFont: MusicXMLStyle = .init(), musicFont: MusicXMLStyle = .init(), lyricStyles: [LyricStyle] = []) {
        self.lineWidths = lineWidths; self.noteSizes = noteSizes; self.distances = distances
        self.glyphs = glyphs; self.wordFont = wordFont; self.musicFont = musicFont; self.lyricStyles = lyricStyles
    }
}

public struct MusicXMLLayoutDefaults: Equatable, Sendable {
    public var millimeters: Double?
    public var tenths: Double?
    public var engraving: MusicXMLEngravingDefaults
    public var page: MusicXMLPageLayout
    public var system: MusicXMLSystemLayout
    public init(millimeters: Double? = nil, tenths: Double? = nil,
                engraving: MusicXMLEngravingDefaults = .init(),
                page: MusicXMLPageLayout = .init(), system: MusicXMLSystemLayout = .init()) {
        self.millimeters = millimeters; self.tenths = tenths; self.engraving = engraving
        self.page = page; self.system = system
    }

    init(element: MusicXMLWrittenElement?) {
        guard let element else { self.init(); return }
        let scaling = MusicXMLLayoutDecoder.child("scaling", in: element)
        self.init(millimeters: scaling.flatMap { MusicXMLLayoutDecoder.positive(
            MusicXMLLayoutDecoder.number(MusicXMLLayoutDecoder.child("millimeters", in: $0)?.text)) },
            tenths: scaling.flatMap { MusicXMLLayoutDecoder.positive(
                MusicXMLLayoutDecoder.number(MusicXMLLayoutDecoder.child("tenths", in: $0)?.text)) },
            engraving: MusicXMLLayoutDecoder.engraving(element),
            page: MusicXMLLayoutDecoder.page(MusicXMLLayoutDecoder.child("page-layout", in: element)),
            system: MusicXMLLayoutDecoder.system(element.children))
    }
}

public struct MusicXMLMeasureLayout: Equatable, Sendable {
    public var width: Double?
    public var label: String?
    public var isImplicit: Bool
    /// Whether this measure's left boundary is independent of other Parts.
    public var isNonControlling: Bool
    public init(width: Double? = nil, label: String? = nil, isImplicit: Bool = false,
                isNonControlling: Bool = false) {
        self.width = width; self.label = label; self.isImplicit = isImplicit
        self.isNonControlling = isNonControlling
    }
    init(attributes: [String: String]) {
        self.init(width: MusicXMLLayoutDecoder.positive(MusicXMLLayoutDecoder.number(attributes["width"])),
            label: MusicXMLLexical.xmlToken(attributes["text"]), isImplicit: MusicXMLLexical.yesNo(attributes["implicit"]) == true,
            isNonControlling: MusicXMLLexical.yesNo(attributes["non-controlling"]) == true)
    }
}

public struct MusicXMLMeasureNumbering: Equatable, Sendable {
    public enum Frequency: String, Sendable { case none, measure, system }
    public let frequency: Frequency
    public let staffNumber: Int
    public let style: MusicXMLStyle
    public let systemDisplay: MusicXMLSystemDisplay?
    public let multipleRestAlways: Bool
    public let multipleRestRange: Bool
    public init(frequency: Frequency, staffNumber: Int, style: MusicXMLStyle = .init(),
                systemDisplay: MusicXMLSystemDisplay? = nil,
                multipleRestAlways: Bool = false, multipleRestRange: Bool = false) {
        self.frequency = frequency; self.staffNumber = staffNumber; self.style = style
        self.systemDisplay = systemDisplay; self.multipleRestAlways = multipleRestAlways
        self.multipleRestRange = multipleRestRange
    }
}

/// A typed print declaration. Presence of empty page/measure layout remains meaningful.
public struct MusicXMLPrintInstruction: Equatable, Sendable {
    public let sourceMeasureID: MusicXMLMeasureID
    public let sourceOrdinal: Int
    public let newPage: Bool?
    public let newSystem: Bool?
    public let pageNumber: String?
    public let blankPages: Int?
    public let page: MusicXMLPageLayout?
    public let system: MusicXMLSystemLayout
    public let hasMeasureLayout: Bool
    public let measureDistance: Double?
    public let numbering: MusicXMLMeasureNumbering?
    public let name: MusicXMLNameDisplay?
    public let abbreviation: MusicXMLNameDisplay?

    public init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int,
                newPage: Bool? = nil, newSystem: Bool? = nil, pageNumber: String? = nil, blankPages: Int? = nil,
                page: MusicXMLPageLayout? = nil, system: MusicXMLSystemLayout = .init(),
                hasMeasureLayout: Bool = false, measureDistance: Double? = nil,
                numbering: MusicXMLMeasureNumbering? = nil,
                name: MusicXMLNameDisplay? = nil, abbreviation: MusicXMLNameDisplay? = nil) {
        self.sourceMeasureID = sourceMeasureID; self.sourceOrdinal = sourceOrdinal
        self.newPage = newPage; self.newSystem = newSystem; self.pageNumber = pageNumber; self.blankPages = blankPages
        self.page = page; self.system = system; self.hasMeasureLayout = hasMeasureLayout
        self.measureDistance = measureDistance; self.numbering = numbering; self.name = name; self.abbreviation = abbreviation
    }

    init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int, element: MusicXMLWrittenElement) {
        let page = MusicXMLLayoutDecoder.child("page-layout", in: element)
        let measure = MusicXMLLayoutDecoder.child("measure-layout", in: element)
        let numbering = MusicXMLLayoutDecoder.child("measure-numbering", in: element).flatMap { item -> MusicXMLMeasureNumbering? in
            guard let frequency = MusicXMLMeasureNumbering.Frequency(rawValue: MusicXMLLexical.xmlToken(item.text) ?? "") else { return nil }
            return .init(frequency: frequency, staffNumber: MusicXMLLexical.xmlToken(item.attributes["staff"]).flatMap(Int.init) ?? 1,
                style: .init(attributes: item.attributes),
                systemDisplay: item.attributes["system"].flatMap(MusicXMLSystemDisplay.init(rawValue:)),
                multipleRestAlways: MusicXMLLexical.yesNo(item.attributes["multiple-rest-always"]) == true,
                multipleRestRange: MusicXMLLexical.yesNo(item.attributes["multiple-rest-range"]) == true)
        }
        self.init(sourceMeasureID: sourceMeasureID, sourceOrdinal: sourceOrdinal,
            newPage: MusicXMLLexical.yesNo(element.attributes["new-page"]),
            newSystem: MusicXMLLexical.yesNo(element.attributes["new-system"]),
            pageNumber: MusicXMLLexical.xmlToken(element.attributes["page-number"]),
            blankPages: MusicXMLLexical.xmlToken(element.attributes["blank-page"]).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil },
            page: page.map { MusicXMLLayoutDecoder.page($0) },
            system: MusicXMLLayoutDecoder.system(element.children, partID: sourceMeasureID.partID, legacySpacing: element.attributes["staff-spacing"]),
            hasMeasureLayout: measure != nil,
            measureDistance: measure.flatMap { MusicXMLLayoutDecoder.nonnegative(
                MusicXMLLayoutDecoder.number(MusicXMLLayoutDecoder.child("measure-distance", in: $0)?.text)) },
            numbering: numbering,
            name: MusicXMLLayoutDecoder.child("part-name-display", in: element).map { .init(element: $0, isDisplayContainer: true) },
            abbreviation: MusicXMLLayoutDecoder.child("part-abbreviation-display", in: element).map { .init(element: $0, isDisplayContainer: true) })
    }
}

public struct MusicXMLMeasureStyle: Equatable, Sendable {
    public enum StaffSelection: Equatable, Sendable { case declaredStaves, number(Int), unsupported }
    public enum Family: String, Hashable, Sendable {
        case multipleRest = "multiple-rest", measureRepeat = "measure-repeat", beatRepeat = "beat-repeat", slash
    }
    public enum Kind: Equatable, Sendable {
        case multipleRest(count: Int, useSymbols: Bool)
        case measureRepeat(count: Int, slashes: Int)
        case beatRepeat(slashes: Int, useDots: Bool, rhythm: MusicXMLBeatUnit?)
        case slash(useStems: Bool, useDots: Bool, rhythm: MusicXMLBeatUnit?)
    }
    public let staffSelection: StaffSelection
    public let family: Family?
    public let isStop: Bool
    public let kind: Kind?
    public let excludedVoices: Set<String>
    public let style: MusicXMLStyle
    public init(staffSelection: StaffSelection = .declaredStaves, family: Family?, isStop: Bool = false,
                kind: Kind?, excludedVoices: Set<String> = [], style: MusicXMLStyle = .init()) {
        self.staffSelection = staffSelection; self.family = family; self.isStop = isStop
        self.kind = kind; self.excludedVoices = excludedVoices; self.style = style
    }

    init(element: MusicXMLWrittenElement) {
        let selection: StaffSelection = element.attributes["number"].map {
            MusicXMLLexical.xmlToken($0).flatMap(Int.init).map(StaffSelection.number) ?? .unsupported
        } ?? .declaredStaves
        let child = element.children.first
        let family = child.flatMap { Family(rawValue: $0.name) }
        let isStop = MusicXMLLexical.xmlToken(child?.attributes["type"]) == "stop"
        let kind = child.flatMap(Self.decodeKind)
        self.init(staffSelection: selection, family: family, isStop: isStop, kind: kind,
            excludedVoices: Set(child?.children.filter { $0.name == "except-voice" }.map(\.text) ?? []),
            style: .init(attributes: element.attributes))
    }

    private static func decodeKind(_ element: MusicXMLWrittenElement) -> Kind? {
        let attributes = element.attributes
        let rhythm = element.children.first(where: { $0.name == "slash-type" })
            .flatMap { MusicXMLNoteType(rawValue: $0.text) }.map {
                MusicXMLBeatUnit(noteType: $0, dotCount: element.children.filter { $0.name == "slash-dot" }.count)
            }
        if element.name == "multiple-rest" {
            guard let count = MusicXMLLexical.xmlToken(element.text).flatMap(Int.init), count > 0 else { return nil }
            return .multipleRest(count: count, useSymbols: MusicXMLLexical.yesNo(attributes["use-symbols"]) == true)
        }
        guard MusicXMLLexical.xmlToken(attributes["type"]) == "start" else { return nil }
        switch element.name {
        case "measure-repeat", "beat-repeat":
            guard let slashes = Int(MusicXMLLexical.xmlToken(attributes["slashes"]) ?? "1"), slashes > 0 else { return nil }
            if element.name == "beat-repeat" {
                return .beatRepeat(slashes: slashes, useDots: MusicXMLLexical.yesNo(attributes["use-dots"]) == true, rhythm: rhythm)
            }
            guard let count = MusicXMLLexical.xmlToken(element.text).flatMap(Int.init), count > 0 else { return nil }
            return .measureRepeat(count: count, slashes: slashes)
        case "slash":
            return .slash(useStems: MusicXMLLexical.yesNo(attributes["use-stems"]) == true,
                useDots: MusicXMLLexical.yesNo(attributes["use-dots"]) == true, rhythm: rhythm)
        default: return nil
        }
    }
}

public struct MusicXMLPartNames: Equatable, Sendable {
    public let partID: String
    public let name: MusicXMLNameDisplay?
    public let abbreviation: MusicXMLNameDisplay?
    public init(partID: String, name: MusicXMLNameDisplay? = nil, abbreviation: MusicXMLNameDisplay? = nil) {
        self.partID = partID; self.name = name; self.abbreviation = abbreviation
    }
    init(partID: String, elements: [MusicXMLWrittenElement]) {
        self.init(partID: partID, name: MusicXMLNameDisplay.header("part-name", in: elements),
            abbreviation: MusicXMLNameDisplay.header("part-abbreviation", in: elements))
    }
}

/// Resolved source printing state. Staff coordinates retain their source part until display mapping.
public struct MusicXMLPrintLayout: Equatable, Sendable {
    public struct ScopedNumbering: Equatable, Sendable {
        public let partID: String
        public let value: MusicXMLMeasureNumbering
        public init(partID: String, value: MusicXMLMeasureNumbering) { self.partID = partID; self.value = value }
    }
    public struct Measure: Equatable, Sendable {
        public var width: Double?
        public var distance: Double?
        public var label: String?
        public var isImplicit = false
        public var isNonControlling = false
        public var newSystem: Bool?
        public var newPage: Bool?
        public var blankPages: Int?
        public var pageNumber: String?
        public var page: MusicXMLPageLayout = .init()
        public var system: MusicXMLSystemLayout = .init()
        public var numbering: ScopedNumbering?
        public var partLabels: [MusicXMLPartNames] = []
        public init() {}
    }
    public let defaults: MusicXMLLayoutDefaults
    public let measures: [MusicXMLMeasureID: Measure]
    public init(defaults: MusicXMLLayoutDefaults = .init(), measures: [MusicXMLMeasureID: Measure] = [:]) {
        self.defaults = defaults; self.measures = measures
    }

    public static func resolve(defaults: MusicXMLLayoutDefaults, partNames: [MusicXMLPartNames],
                               measures: [MusicXMLMeasure], measureLayouts: [MusicXMLMeasureID: MusicXMLMeasureLayout],
                               prints: [MusicXMLPrintInstruction], primaryPartID: String?) -> Self {
        guard !prints.isEmpty || !measureLayouts.isEmpty || defaults.page != .init()
                || defaults.system != .init() || partNames.contains(where: { $0.name != nil || $0.abbreviation != nil })
        else { return .init(defaults: defaults) }
        // Printing state is shared at actual common source boundaries. With
        // independent measures, equal Part-local ticks do not identify one.
        struct BoundaryKey: Hashable {
            let visit: Int
            var negative = false
            var offset: UInt = 0
            var zeroOrder = 0
            var owner: MusicXMLMeasureID?
            var number: String?
        }
        let byMeasure = Dictionary(grouping: prints, by: \.sourceMeasureID)
        let parts = Dictionary(grouping: measures, by: \.partID)
        var keys: [MusicXMLMeasureID: BoundaryKey] = [:]
        if measureLayouts.values.contains(where: \.isNonControlling) {
            var commonOrders: [Int: Int] = [:]
            for spans in parts.values {
                let local = Dictionary(spans.map { ($0.sourceMeasureID, $0) }, uniquingKeysWith: { first, _ in first })
                    .values.sorted { $0.sourceMeasureIndex < $1.sourceMeasureIndex }
                var visit = -1
                var anchor: Int?
                for span in local {
                    let id = span.sourceMeasureID
                    let independent = measureLayouts[id]?.isNonControlling == true
                    if !independent { visit += 1; anchor = span.startTick }
                    if anchor == nil { anchor = span.startTick }
                    let negative = span.startTick < anchor!
                    let magnitude = negative ? UInt(bitPattern: anchor!) &- UInt(bitPattern: span.startTick)
                        : UInt(bitPattern: span.startTick) &- UInt(bitPattern: anchor!)
                    keys[id] = .init(visit: visit, negative: negative, offset: magnitude,
                        owner: independent ? id : nil, number: independent ? nil : id.sourceNumberToken)
                }
                for indices in Dictionary(grouping: local.indices, by: { keys[local[$0].sourceMeasureID]!.visit }).values {
                    guard indices.contains(where: { keys[local[$0].sourceMeasureID]?.owner != nil }) else { continue }
                    let zeros = Dictionary(grouping: indices.filter { local[$0].startTick == local[$0].endTick }) { index in
                        let value = keys[local[index].sourceMeasureID]!
                        return BoundaryKey(visit: value.visit, negative: value.negative, offset: value.offset)
                    }
                    for (position, orders) in zeros {
                        for (ordinal, index) in orders.enumerated() {
                            keys[local[index].sourceMeasureID]?.zeroOrder = ordinal - orders.count
                        }
                        if !position.negative, position.offset == 0 {
                            commonOrders[position.visit] = min(commonOrders[position.visit] ?? 0, -orders.count)
                        }
                    }
                }
            }
            for (id, key) in keys where key.owner == nil {
                keys[id]?.zeroOrder = commonOrders[key.visit] ?? 0
            }
        }
        func boundary(_ span: MusicXMLMeasure) -> BoundaryKey {
            keys[span.sourceMeasureID] ?? .init(visit: span.startTick)
        }
        func precedes(_ a: BoundaryKey, _ b: BoundaryKey) -> Bool {
            if a.visit != b.visit { return a.visit < b.visit }
            if a.negative != b.negative { return a.negative }
            if a.offset != b.offset { return a.negative ? a.offset > b.offset : a.offset < b.offset }
            if a.zeroOrder != b.zeroOrder { return a.zeroOrder < b.zeroOrder }
            if (a.owner == nil) != (b.owner == nil) { return a.owner == nil }
            if let left = a.owner, let right = b.owner {
                return (left.partID, left.sourceMeasureIndex) < (right.partID, right.sourceMeasureIndex)
            }
            return (a.number ?? "") < (b.number ?? "")
        }
        let order = partNames.map(\.partID) + parts.keys.sorted()
        let first = primaryPartID.flatMap { parts[$0] == nil ? nil : $0 } ?? order.first { parts[$0] != nil }
        var result: [MusicXMLMeasureID: Measure] = [:]
        var firstByBoundary: [BoundaryKey: Measure] = [:]
        var labelsByBoundary: [BoundaryKey: [MusicXMLPartNames]] = [:]
        for part in ([first].compactMap { $0 } + parts.keys.sorted().filter { $0 != first }) {
            var numbering: ScopedNumbering?
            var label = partNames.first { $0.partID == part } ?? .init(partID: part)
            for span in (parts[part] ?? []).sorted(by: { $0.sourceMeasureIndex < $1.sourceMeasureIndex }) {
                let id = span.sourceMeasureID
                let attributes = measureLayouts[id] ?? .init()
                let position = boundary(span)
                var value = part == first ? Measure() : (firstByBoundary[position] ?? .init())
                value.width = attributes.width ?? value.width
                value.label = attributes.label ?? id.sourceNumberToken
                value.isImplicit = attributes.isImplicit
                // A primary Part's printing defaults never confer its boundary ownership.
                value.isNonControlling = attributes.isNonControlling
                for print in (byMeasure[id] ?? []).sorted(by: { $0.sourceOrdinal < $1.sourceOrdinal }) {
                    if part == first || firstByBoundary[position] == nil {
                        value.newPage = print.newPage ?? value.newPage
                        value.newSystem = print.newSystem ?? value.newSystem
                        if value.newPage == true { value.pageNumber = print.pageNumber; value.blankPages = print.blankPages }
                        if let page = print.page { value.page = page }
                        if print.hasMeasureLayout { value.distance = print.measureDistance }
                        value.system = value.system.overriding(print.system)
                    } else {
                        value.system.mergeStaffDistances(print.system.staffDistances)
                    }
                    if let declared = print.numbering { numbering = .init(partID: part, value: declared) }
                    if let name = print.name {
                        label = .init(partID: part, name: name, abbreviation: label.abbreviation)
                    }
                    if let abbreviation = print.abbreviation {
                        label = .init(partID: part, name: label.name, abbreviation: abbreviation)
                    }
                }
                value.numbering = numbering ?? value.numbering
                labelsByBoundary[position, default: []].append(label)
                result[id] = value
                if part == first { firstByBoundary[position] = value }
                else if var owner = firstByBoundary[position] {
                    owner.system.mergeStaffDistances(value.system.staffDistances)
                    firstByBoundary[position] = owner
                }
            }
        }
        var activeLabels: [String: MusicXMLPartNames] = [:]
        let measuresByBoundary = Dictionary(grouping: measures, by: boundary)
        for position in measuresByBoundary.keys.sorted(by: precedes) {
            for label in labelsByBoundary[position] ?? [] { activeLabels[label.partID] = label }
            let labels = activeLabels.values.sorted { $0.partID < $1.partID }
            for span in measuresByBoundary[position] ?? [] {
                if let owner = firstByBoundary[position] { result[span.sourceMeasureID]?.system = owner.system }
                result[span.sourceMeasureID]?.partLabels = labels
            }
        }
        return .init(defaults: defaults, measures: result)
    }
}

public struct MusicXMLMeasureStyleDeclaration: Equatable, Sendable {
    public let sourceMeasureID: MusicXMLMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let declaredStaffCount: Int?
    public let content: MusicXMLMeasureStyle
    public init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int, offsetTicks: Int,
                declaredStaffCount: Int?, content: MusicXMLMeasureStyle) {
        self.sourceMeasureID = sourceMeasureID; self.sourceOrdinal = sourceOrdinal
        self.offsetTicks = offsetTicks; self.declaredStaffCount = declaredStaffCount; self.content = content
    }
}

/// A format-resolved abbreviation interval in an actual source measure visit.
public struct MusicXMLMeasureStyleSpan: Equatable, Sendable {
    public let declarationMeasureID: MusicXMLMeasureID
    public let declarationOrdinal: Int
    public let measure: MusicXMLMeasure
    public let staffNumber: Int
    public let startTick: Int
    public let endTick: Int
    public let writtenTick: Int
    public let groupOffset: Int
    public let kind: MusicXMLMeasureStyle.Kind
    public let excludedVoices: Set<String>
    public let style: MusicXMLStyle
    public init(declarationMeasureID: MusicXMLMeasureID, declarationOrdinal: Int,
                measure: MusicXMLMeasure, staffNumber: Int, startTick: Int, endTick: Int,
                writtenTick: Int, groupOffset: Int, kind: MusicXMLMeasureStyle.Kind,
                excludedVoices: Set<String>, style: MusicXMLStyle) {
        self.declarationMeasureID = declarationMeasureID; self.declarationOrdinal = declarationOrdinal
        self.measure = measure; self.staffNumber = staffNumber; self.startTick = startTick; self.endTick = endTick
        self.writtenTick = writtenTick; self.groupOffset = groupOffset; self.kind = kind
        self.excludedVoices = excludedVoices; self.style = style
    }

    private struct Active {
        let declaration: MusicXMLMeasureStyleDeclaration
        let kind: MusicXMLMeasureStyle.Kind
        let measureIndex: Int
    }

    public static func resolve(sourceMeasures: [MusicXMLMeasure], performedMeasures: [MusicXMLMeasure],
                               noteScopes: [MusicXMLScope], clefScopes: [MusicXMLScope],
                               declarations: [MusicXMLMeasureStyleDeclaration]) -> [Self] {
        guard !declarations.isEmpty else { return [] }
        let byMeasure = Dictionary(grouping: declarations, by: \.sourceMeasureID)
        let visits = Dictionary(grouping: performedMeasures, by: \.sourceMeasureID)
        let notesByPart = Dictionary(grouping: noteScopes, by: \.partID)
        let measuresByPart = Dictionary(grouping: sourceMeasures, by: \.partID)
        var result: [Self] = []
        for partID in measuresByPart.keys.sorted() {
            let measures = (measuresByPart[partID] ?? []).sorted { $0.sourceMeasureIndex < $1.sourceMeasureIndex }
            let localDeclarations = declarations.filter { $0.sourceMeasureID.partID == partID }
            guard !localDeclarations.isEmpty else { continue }
            let declaredNumbers = localDeclarations.compactMap { declaration -> Int? in
                if case let .number(number) = declaration.content.staffSelection { return number }
                return nil
            }
            let staves = Set((notesByPart[partID] ?? []).map { $0.staff ?? 1 })
                .union(clefScopes.filter { $0.partID == partID }.compactMap(\.staff))
                .union(declaredNumbers)
                .union(localDeclarations.contains { ($0.declaredStaffCount ?? 0) >= 2 } ? [2] : [])
            for staff in staves.union([1]).sorted() where staff > 0 {
                var active: [MusicXMLMeasureStyle.Family: Active] = [:]
                for (index, measure) in measures.enumerated() {
                    let (length, overflow) = measure.endTick.subtractingReportingOverflow(measure.startTick)
                    guard !overflow, length > 0 else { continue }
                    if let rest = active[.multipleRest], case let .multipleRest(count, _) = rest.kind,
                       index - rest.measureIndex >= count { active.removeValue(forKey: .multipleRest) }
                    let events = (byMeasure[measure.sourceMeasureID] ?? []).filter {
                        switch $0.content.staffSelection {
                        case .declaredStaves: $0.declaredStaffCount.map { staff <= $0 } ?? true
                        case let .number(number): number == staff
                        case .unsupported: false
                        }
                    }.sorted {
                        $0.offsetTicks == $1.offsetTicks ? $0.sourceOrdinal < $1.sourceOrdinal : $0.offsetTicks < $1.offsetTicks
                    }
                    func emit(_ style: Active, from start: Int, to end: Int) {
                        guard start < end else { return }
                        for visit in visits[measure.sourceMeasureID] ?? [] {
                            let (duration, durationOverflow) = visit.endTick.subtractingReportingOverflow(visit.startTick)
                            guard !durationOverflow else { continue }
                            let upper = min(end, duration)
                            guard start < upper else { continue }
                            let (a, aOverflow) = visit.startTick.addingReportingOverflow(start)
                            let (b, bOverflow) = visit.startTick.addingReportingOverflow(upper)
                            let (written, writtenOverflow) = measure.startTick.addingReportingOverflow(start)
                            guard !aOverflow, !bOverflow, !writtenOverflow else { continue }
                            result.append(.init(declarationMeasureID: style.declaration.sourceMeasureID,
                                declarationOrdinal: style.declaration.sourceOrdinal, measure: visit, staffNumber: staff,
                                startTick: a, endTick: b, writtenTick: written, groupOffset: index - style.measureIndex,
                                kind: style.kind, excludedVoices: style.declaration.content.excludedVoices,
                                style: style.declaration.content.style))
                        }
                    }
                    var beginnings = Dictionary(uniqueKeysWithValues: active.keys.map { ($0, 0) })
                    for event in events {
                        guard let family = event.content.family else { continue }
                        let offset = min(length, max(0, event.offsetTicks))
                        guard event.content.isStop || event.content.kind != nil else { continue }
                        if let previous = active.removeValue(forKey: family) {
                            emit(previous, from: beginnings.removeValue(forKey: family) ?? 0, to: offset)
                        }
                        if let kind = event.content.kind, !event.content.isStop {
                            active[family] = Active(declaration: event, kind: kind, measureIndex: index)
                            beginnings[family] = offset
                        }
                    }
                    for family in active.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                        if let style = active[family] { emit(style, from: beginnings[family] ?? 0, to: length) }
                    }
                }
            }
        }
        return result.sorted {
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            if $0.staffNumber != $1.staffNumber { return $0.staffNumber < $1.staffNumber }
            if $0.measure.partID != $1.measure.partID { return $0.measure.partID < $1.measure.partID }
            return $0.declarationOrdinal < $1.declarationOrdinal
        }
    }
}

enum MusicXMLLayoutDecoder {
    static func child(_ name: String, in element: MusicXMLWrittenElement) -> MusicXMLWrittenElement? {
        element.children.first { $0.name == name }
    }
    static func number(_ token: String?) -> Double? { MusicXMLLexical.finiteNumber(token) }
    static func positive(_ value: Double?) -> Double? { value.flatMap { $0 > 0 ? $0 : nil } }
    static func nonnegative(_ value: Double?) -> Double? { value.flatMap { $0 >= 0 ? $0 : nil } }

    static func page(_ element: MusicXMLWrittenElement?) -> MusicXMLPageLayout {
        guard let element else { return .init() }
        var value = MusicXMLPageLayout(width: positive(number(child("page-width", in: element)?.text)),
            height: positive(number(child("page-height", in: element)?.text)))
        for item in element.children where item.name == "page-margins" {
            guard let scope = MusicXMLPageLayout.MarginScope(rawValue: MusicXMLLexical.xmlToken(item.attributes["type"]) ?? "both") else { continue }
            value.margins[scope] = .init(left: number(child("left-margin", in: item)?.text),
                right: number(child("right-margin", in: item)?.text), top: number(child("top-margin", in: item)?.text),
                bottom: number(child("bottom-margin", in: item)?.text))
        }
        return value
    }

    static func system(_ children: [MusicXMLWrittenElement], partID: String? = nil, legacySpacing: String? = nil) -> MusicXMLSystemLayout {
        var value = MusicXMLSystemLayout()
        if let element = children.first(where: { $0.name == "system-layout" }) {
            if let margins = child("system-margins", in: element) {
                value.leftMargin = number(child("left-margin", in: margins)?.text)
                value.rightMargin = number(child("right-margin", in: margins)?.text)
            }
            value.distance = nonnegative(number(child("system-distance", in: element)?.text))
            value.topDistance = nonnegative(number(child("top-system-distance", in: element)?.text))
            if let dividers = child("system-dividers", in: element) {
                func divider(_ name: String) -> MusicXMLSystemLayout.Divider? {
                    child(name, in: dividers).map {
                        .init(isVisible: MusicXMLLexical.yesNo($0.attributes["print-object"]) != false, style: .init(attributes: $0.attributes))
                    }
                }
                value.leftDivider = divider("left-divider"); value.rightDivider = divider("right-divider")
            }
        }
        if let spacing = nonnegative(number(legacySpacing)) { value.staffDistances.append(.init(partID: nil, staffNumber: 2, distance: spacing)) }
        for item in children where item.name == "staff-layout" {
            let staff = MusicXMLLexical.xmlToken(item.attributes["number"]).flatMap(Int.init) ?? 1
            if let distance = nonnegative(number(child("staff-distance", in: item)?.text)) {
                value.staffDistances.append(.init(partID: partID, staffNumber: staff, distance: distance))
            }
        }
        return value
    }

    static func engraving(_ defaults: MusicXMLWrittenElement) -> MusicXMLEngravingDefaults {
        var widths: [MusicXMLEngravingDefaults.LineRole: Double] = [:]
        var sizes: [MusicXMLEngravingDefaults.NoteSizeRole: Double] = [:]
        var distances: [MusicXMLEngravingDefaults.DistanceRole: Double] = [:]
        var glyphs: [MusicXMLEngravingDefaults.GlyphRole: String] = [:]
        for element in child("appearance", in: defaults)?.children ?? [] {
            guard let kind = MusicXMLLexical.xmlToken(element.attributes["type"]), !kind.isEmpty else { continue }
            switch element.name {
            case "line-width": if let value = nonnegative(number(element.text)) { widths[.init(kind)] = value }
            case "note-size": if let value = nonnegative(number(element.text)) { sizes[.init(kind)] = value }
            case "distance": if let value = nonnegative(number(element.text)) { distances[.init(kind)] = value }
            case "glyph": if let glyph = MusicXMLLexical.xmlToken(element.text), !glyph.isEmpty { glyphs[.init(kind)] = glyph }
            default: break
            }
        }
        return .init(lineWidths: widths, noteSizes: sizes, distances: distances, glyphs: glyphs,
            wordFont: child("word-font", in: defaults).map { .init(attributes: $0.attributes) } ?? .init(),
            musicFont: child("music-font", in: defaults).map { .init(attributes: $0.attributes) } ?? .init(),
            lyricStyles: defaults.children.compactMap { element in
                guard ["lyric-font", "lyric-language"].contains(element.name) else { return nil }
                return .init(verse: .init(number: MusicXMLLexical.xmlToken(element.attributes["number"]), name: MusicXMLLexical.xmlToken(element.attributes["name"])),
                    style: .init(attributes: element.attributes.filter { !["number", "name"].contains($0.key) }))
            })
    }
}
