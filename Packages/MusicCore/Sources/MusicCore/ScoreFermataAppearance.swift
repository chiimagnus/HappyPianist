import Foundation

/// The written hold sign does not determine the duration of the performed hold.
public struct ScoreFermataAppearance: Equatable, Sendable {
    public enum Shape: String, CaseIterable, Sendable {
        case normal, angled, square
        case doubleAngled = "double-angled"
        case doubleSquare = "double-square"
        case doubleDot = "double-dot"
        case halfCurve = "half-curve"
        case curlew
    }

    public enum Orientation: String, CaseIterable, Sendable {
        case upright, inverted
    }

    public let shapeToken: String
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool

    public init(shapeToken: String, attributes: [String: String] = [:], isPrintObjectVisible: Bool = true) {
        self.shapeToken = shapeToken
        self.attributes = attributes
        self.isPrintObjectVisible = isPrintObjectVisible
    }

    public var shape: Shape? {
        let token = shapeToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? .normal : Shape(rawValue: token)
    }

    public var orientation: Orientation? {
        guard let token = attributes["type"] else {
            // ponytail: 旧导入文件可能含非规范 placement；保留既有显式位置，
            // 但合法 type 始终优先，未指定 type 和 placement 时按 MusicXML upright。
            return attributes["placement"] == "below" ? .inverted : .upright
        }
        return Orientation(rawValue: token.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public var isRenderable: Bool { shape != nil && orientation != nil }
}
