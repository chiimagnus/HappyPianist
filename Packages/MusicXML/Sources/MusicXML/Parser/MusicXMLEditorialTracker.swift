import MusicCore

/// Single streaming owner tracker for every editorial group in the schema.
/// It retains source coordinates without building a second XML tree. Range
/// declarations are resolved in written order, independently for each part
/// and owner path, before performed traversal.
struct MusicXMLEditorialTracker {
    private struct RangeKey: Hashable {
        let partID: String?
        let ownerPath: [String]
    }

    private struct Owner {
        let path: [String]
        let indices: [Int]
        let attributes: [String: String]
        let measure: ScoreSourceMeasureID?
        let offset: Int?
        let rangeKey: RangeKey
        var editorial: ScoreEditorial
        var soundDeclarations: [[String: String]] = []
    }

    private static let ownerNames: Set<String> = [
        "part-group", "attributes", "backup", "barline", "direction",
        "figure", "figured-bass", "forward", "harmony", "note", "lyric", "notations"
    ]
    private var indices: [Int] = []
    private var nextChildIndices: [Int] = []
    private var owners: [Owner] = []
    private var ranges: [RangeKey: [ScoreEditorial.Annotation]] = [:]
    private var leafAttributes: [String: String] = [:]
    private(set) var records: [MusicXMLEditorialRecord] = []

    mutating func begin(path: [String], attributes: [String: String],
                        measure: ScoreSourceMeasureID?, offset: Int?) {
        if let parent = nextChildIndices.indices.last {
            indices.append(nextChildIndices[parent])
            nextChildIndices[parent] += 1
        } else {
            indices.append(0)
        }
        nextChildIndices.append(0)
        guard let name = path.last else { return }
        if (name == "level" || name == "footnote"), owners.last?.path == Array(path.dropLast()) {
            leafAttributes = attributes
        }
        if name == "sound", let index = owners.indices.last, owners[index].path.last == "direction",
           owners[index].path == Array(path.dropLast()) {
            owners[index].soundDeclarations.append(attributes)
        }
        guard Self.ownerNames.contains(name) else { return }
        let key = RangeKey(partID: measure?.partID, ownerPath: path)
        owners.append(.init(path: path, indices: indices, attributes: attributes,
            measure: measure, offset: offset, rangeKey: key,
            editorial: .init(inheritedLevels: ranges[key] ?? [])))
    }

    func editorial(for owner: String) -> ScoreEditorial? {
        guard let frame = owners.last(where: { $0.path.last == owner }),
              !frame.editorial.isEmpty else { return nil }
        return frame.editorial
    }

    mutating func readLeaf(path: [String], text: String) {
        guard let name = path.last, name == "level" || name == "footnote",
              let index = owners.indices.last, owners[index].path == Array(path.dropLast()) else { return }
        let annotation = ScoreEditorial.Annotation(text: text, attributes: leafAttributes)
        leafAttributes = [:]
        if name == "footnote" {
            owners[index].editorial.footnote = annotation
            return
        }
        owners[index].editorial.level = annotation
        let key = owners[index].rangeKey
        switch annotation.attributes["type"] {
        case "start":
            ranges[key, default: []].append(annotation)
        case "stop":
            if let matched = ranges[key]?.lastIndex(where: { $0.text == annotation.text }) {
                ranges[key]?.remove(at: matched)
            }
            if ranges[key]?.isEmpty == true { ranges.removeValue(forKey: key) }
        default:
            break
        }
    }

    mutating func end(path: [String]) {
        if let owner = owners.last, owner.path == path {
            owners.removeLast()
            if !owner.editorial.isEmpty {
                records.append(.init(ownerPath: owner.path, childIndices: owner.indices,
                    ownerAttributes: owner.attributes, sourceMeasureID: owner.measure,
                    offsetTicks: owner.offset, soundDeclarations: owner.soundDeclarations, editorial: owner.editorial))
            }
        }
        indices.removeLast()
        nextChildIndices.removeLast()
    }
}
