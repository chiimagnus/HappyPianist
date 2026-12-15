/// Editorial annotations and their resolved visual/reference state.
public struct ScoreEditorial: Equatable, Hashable, Sendable {
    public struct Display: Equatable, Hashable, Sendable {
        public var parenthesized: Bool? {
            didSet { hasParenthesized = parenthesized != nil }
        }
        public var bracketed: Bool? {
            didSet { hasBracketed = bracketed != nil }
        }
        public var hasParenthesized: Bool
        public var hasBracketed: Bool
        public var size: ScoreNoteSize?
        public var hasSize: Bool

        public init(parenthesized: Bool? = nil, bracketed: Bool? = nil, size: ScoreNoteSize? = nil, hasSize: Bool? = nil,
                    hasParenthesized: Bool? = nil, hasBracketed: Bool? = nil) {
            self.parenthesized = parenthesized
            self.bracketed = bracketed
            self.hasParenthesized = hasParenthesized ?? (parenthesized != nil)
            self.hasBracketed = hasBracketed ?? (bracketed != nil)
            self.size = size
            self.hasSize = hasSize ?? (size != nil)
        }
        public var isEmpty: Bool { !hasParenthesized && !hasBracketed && !hasSize }

        public func merging(_ explicit: Self) -> Self {
            .init(parenthesized: explicit.hasParenthesized ? explicit.parenthesized : parenthesized,
                  bracketed: explicit.hasBracketed ? explicit.bracketed : bracketed,
                  size: explicit.hasSize ? explicit.size : size, hasSize: hasSize || explicit.hasSize,
                  hasParenthesized: hasParenthesized || explicit.hasParenthesized,
                  hasBracketed: hasBracketed || explicit.hasBracketed)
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
