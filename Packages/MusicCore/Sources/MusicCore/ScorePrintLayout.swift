/// Written page and system preferences. Distances are global staff spaces,
/// independent of local staff size or performance time.
public struct ScorePrintLayout: Equatable, Sendable {
    public struct Margins: Equatable, Sendable {
        public var left: Double?
        public var right: Double?
        public var top: Double?
        public var bottom: Double?

        public init(left: Double? = nil, right: Double? = nil,
                    top: Double? = nil, bottom: Double? = nil) {
            self.left = left
            self.right = right
            self.top = top
            self.bottom = bottom
        }

        public func overriding(_ other: Self) -> Self {
            .init(left: other.left ?? left, right: other.right ?? right,
                  top: other.top ?? top, bottom: other.bottom ?? bottom)
        }
    }

    public enum MarginScope: String, Sendable {
        case both, odd, even
    }

    public struct Page: Equatable, Sendable {
        public var width: Double?
        public var height: Double?
        public var margins: [MarginScope: Margins]

        public init(width: Double? = nil, height: Double? = nil,
                    margins: [MarginScope: Margins] = [:]) {
            self.width = width
            self.height = height
            self.margins = margins
        }

        public func resolvedMargins(pageNumber: Int, override: Self = .init()) -> Margins {
            let scope: MarginScope = pageNumber.isMultiple(of: 2) ? .even : .odd
            return (margins[.both] ?? .init())
                .overriding(margins[scope] ?? .init())
                .overriding(override.margins[.both] ?? .init())
                .overriding(override.margins[scope] ?? .init())
        }
    }

    public struct Divider: Equatable, Sendable {
        public let isVisible: Bool
        public let style: ScoreWrittenStyle

        public init(isVisible: Bool, style: ScoreWrittenStyle = .init()) {
            self.isVisible = isVisible
            self.style = style
        }
    }

    public struct System: Equatable, Sendable {
        public var leftMargin: Double?
        public var rightMargin: Double?
        public var distance: Double?
        public var topDistance: Double?
        public var staffDistances: [Int: Double]
        public var leftDivider: Divider?
        public var rightDivider: Divider?

        public init(leftMargin: Double? = nil, rightMargin: Double? = nil,
                    distance: Double? = nil, topDistance: Double? = nil,
                    staffDistances: [Int: Double] = [:], leftDivider: Divider? = nil,
                    rightDivider: Divider? = nil) {
            self.leftMargin = leftMargin
            self.rightMargin = rightMargin
            self.distance = distance
            self.topDistance = topDistance
            self.staffDistances = staffDistances
            self.leftDivider = leftDivider
            self.rightDivider = rightDivider
        }

        public func overriding(_ other: Self) -> Self {
            .init(leftMargin: other.leftMargin ?? leftMargin,
                  rightMargin: other.rightMargin ?? rightMargin,
                  distance: other.distance ?? distance, topDistance: other.topDistance ?? topDistance,
                  staffDistances: staffDistances.merging(other.staffDistances) { _, new in new },
                  leftDivider: other.leftDivider ?? leftDivider, rightDivider: other.rightDivider ?? rightDivider)
        }
    }

    public struct Numbering: Equatable, Sendable {
        public enum Frequency: String, Sendable { case none, measure, system }
        public let frequency: Frequency
        public let systemDisplay: ScoreSystemDisplay?
        public let multipleRestAlways: Bool
        public let multipleRestRange: Bool
        public let staffNumber: Int
        public let style: ScoreWrittenStyle

        public init(frequency: Frequency, staffNumber: Int, style: ScoreWrittenStyle = .init(),
                    systemDisplay: ScoreSystemDisplay? = nil, multipleRestAlways: Bool = false,
                    multipleRestRange: Bool = false) {
            self.frequency = frequency
            self.systemDisplay = systemDisplay
            self.multipleRestAlways = multipleRestAlways
            self.multipleRestRange = multipleRestRange
            self.staffNumber = staffNumber
            self.style = style
        }
    }

    public struct NameDisplay: Equatable, Sendable {
        public struct Run: Equatable, Sendable {
            public let text: String
            public let isAccidental: Bool
            public let accidental: ScoreWrittenAccidental?
            public let style: ScoreWrittenStyle

            public init(text: String, isAccidental: Bool, accidental: ScoreWrittenAccidental? = nil, style: ScoreWrittenStyle = .init()) {
                self.text = text
                self.isAccidental = isAccidental
                self.accidental = accidental
                self.style = style
            }
        }

        public let isVisible: Bool
        public let runs: [Run]

        public init(isVisible: Bool, runs: [Run]) {
            self.isVisible = isVisible
            self.runs = runs
        }
    }

    public struct PartLabel: Equatable, Sendable {
        public let partID: String
        public let staffNumbers: [Int]
        public var name: NameDisplay?
        public var abbreviation: NameDisplay?

        public init(partID: String, staffNumbers: [Int], name: NameDisplay? = nil,
                    abbreviation: NameDisplay? = nil) {
            self.partID = partID
            self.staffNumbers = staffNumbers
            self.name = name
            self.abbreviation = abbreviation
        }
    }

    public struct Measure: Equatable, Sendable {
        public var width: Double?
        public var distance: Double?
        public var label: String?
        public var isImplicit = false
        /// This source measure's left boundary does not control other Parts.
        public var isNonControlling = false
        public var newSystem: Bool?
        public var newPage: Bool?
        public var blankPages: Int?
        public var pageNumber: String?
        public var page: Page = .init()
        public var system: System = .init()
        public var numbering: Numbering?
        public var partLabels: [PartLabel] = []

        public init() {}
    }

    public let engraving: ScoreEngravingDefaults
    public let millimeters: Double?
    public let tenths: Double?
    public let page: Page
    public let system: System
    public let measures: [ScoreSourceMeasureID: Measure]

    public init(millimeters: Double? = nil, tenths: Double? = nil,
                engraving: ScoreEngravingDefaults = .init(),
                page: Page = .init(), system: System = .init(),
                measures: [ScoreSourceMeasureID: Measure] = [:]) {
        self.engraving = engraving
        self.millimeters = millimeters
        self.tenths = tenths
        self.page = page
        self.system = system
        self.measures = measures
    }

    public func measure(_ id: ScoreSourceMeasureID) -> Measure { measures[id] ?? .init() }
}
