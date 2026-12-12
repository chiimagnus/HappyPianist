import Foundation

/// Editorial text is not a musical event. A level may describe a single
/// owner or a range of owners; its source declaration stays distinguishable
/// from the inherited display and reference state.
public struct ScoreEditorial: Equatable, Hashable, Sendable {
    public struct Annotation: Equatable, Hashable, Sendable {
        public let text: String
        public let attributes: [String: String]

        public init(text: String, attributes: [String: String] = [:]) {
            self.text = text
            self.attributes = attributes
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
        level?.attributes["reference"] == "yes"
            || inheritedLevels.contains { $0.attributes["reference"] == "yes" }
    }
    public var displayAttributes: [String: String] {
        (inheritedLevels + [level].compactMap { $0 }).reduce(into: [:]) { result, value in
            for key in ["parentheses", "bracket", "size"] {
                if let token = value.attributes[key] { result[key] = token }
            }
        }
    }
}
