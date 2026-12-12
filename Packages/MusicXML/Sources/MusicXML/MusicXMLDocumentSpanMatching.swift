/// Resolve only edges forced by every maximum matching of adjacent document boundaries.
/// Shared by source-addressed spans whose MusicXML number can be reused.
enum MusicXMLDocumentSpanMatching {
    static func forced<Span>(ordered: [Int], isContinuation: (Int) -> Bool,
                             completeSpan: ([Int]) -> Span?, indices: (Span) -> [Int])
        -> (spans: [Span], ambiguous: Set<Int>) {
        let boundaries = ordered.indices.filter { !isContinuation(ordered[$0]) }
        guard boundaries.count >= 2 else { return ([], []) }
        let edges = zip(boundaries, boundaries.dropFirst()).map { a, b in
            completeSpan(Array(ordered[a...b]))
        }
        let n = boundaries.count
        var prefix = Array(repeating: 0, count: n + 1)
        var suffix = prefix
        for i in 2...n {
            prefix[i] = max(prefix[i - 1], prefix[i - 2] + (edges[i - 2] == nil ? 0 : 1))
        }
        for i in stride(from: n - 2, through: 0, by: -1) {
            suffix[i] = max(suffix[i + 1], suffix[i + 2] + (edges[i] == nil ? 0 : 1))
        }
        var forced: [Span] = []
        var ambiguous: Set<Int> = []
        for (i, candidate) in edges.enumerated() {
            guard let candidate,
                  prefix[i] + 1 + suffix[i + 2] == prefix[n] else { continue }
            if prefix[i + 1] + suffix[i + 1] < prefix[n] {
                forced.append(candidate)
            } else {
                ambiguous.formUnion(indices(candidate))
            }
        }
        return (forced, ambiguous)
    }
}
