import Foundation

/// The address of an element in the original XML and the parser's partwise order.
/// Paths contain element-child indices. Programmatic values need no XML address.
public struct MusicXMLSourceReference: Equatable, Hashable, Sendable {
    public let originalElementPath: [Int]?
    public let partwiseElementPath: [Int]

    public init(originalElementPath: [Int]?, partwiseElementPath: [Int]) {
        self.originalElementPath = originalElementPath
        self.partwiseElementPath = partwiseElementPath
    }
}

/// Bytes obtained by the same input read that produced the typed document.
public struct MusicXMLSource: Equatable, Sendable {
    public enum Container: String, Sendable { case xml, mxl }
    public enum Root: String, Sendable { case partwise = "score-partwise", timewise = "score-timewise" }

    public let container: Container
    public let originalData: Data
    public let scoreXMLData: Data
    public let root: Root
    public let rootfilePath: String?
    public let imageResources: [String: MusicXMLImageResource]

    public init(container: Container, originalData: Data, scoreXMLData: Data,
                root: Root, rootfilePath: String? = nil,
                imageResources: [String: MusicXMLImageResource] = [:]) {
        self.container = container
        self.originalData = originalData
        self.scoreXMLData = scoreXMLData
        self.root = root
        self.rootfilePath = rootfilePath
        self.imageResources = imageResources
    }
}
