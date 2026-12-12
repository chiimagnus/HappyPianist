/// Editorial annotations and their resolved visual/reference state.
public struct ScoreEditorial: Equatable, Hashable, Sendable {
    public struct Display: Equatable, Hashable, Sendable {
        public var parenthesized: Bool?
        public var bracketed: Bool?
        public var size: ScoreNoteSize?
        public var hasSize: Bool

        public init(parenthesized: Bool? = nil, bracketed: Bool? = nil, size: ScoreNoteSize? = nil, hasSize: Bool? = nil) {
            self.parenthesized = parenthesized
            self.bracketed = bracketed
            self.size = size
            self.hasSize = hasSize ?? (size != nil)
        }
        public var isEmpty: Bool { parenthesized == nil && bracketed == nil && !hasSize }

        public func merging(_ explicit: Self) -> Self {
            .init(parenthesized: explicit.parenthesized ?? parenthesized,
                  bracketed: explicit.bracketed ?? bracketed,
                  size: explicit.hasSize ? explicit.size : size, hasSize: hasSize || explicit.hasSize)
        }
    }

    public struct Annotation: Equatable, Hashable, Sendable {
        public let text: String
        public let style: ScoreWrittenStyle
        public let isReference: Bool
        public let display: Display

        public init(text: String, style: ScoreWrittenStyle = .init(),
                    isReference: Bool = false, display: Display = .init()) {
            self.text = text
            self.style = style
            self.isReference = isReference
            self.display = display
        }
    }

    public var footnote: Annotation?
    public var level: Annotation?
    public var inheritedLevels: [Annotation]

    public init(footnote: Annotation? = nil, level: Annotation? = nil,
                inheritedLevels: [Annotation] = []) {
        self.footnote = footnote
        self.level = level
        self.inheritedLevels = inheritedLevels
    }

    public var isEmpty: Bool { footnote == nil && level == nil && inheritedLevels.isEmpty }
    public var isReference: Bool {
        level?.isReference == true || inheritedLevels.contains(where: \.isReference)
    }
    public var display: Display {
        (inheritedLevels + [level].compactMap { $0 }).reduce(.init()) { $0.merging($1.display) }
    }
}
