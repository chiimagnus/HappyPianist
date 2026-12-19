import Foundation

enum RecitalResourceMotion: Equatable {
    case keysOnly
    case clip(ClosedRange<Double>)
    case full
    case unavailable(String)

    var hasPreparedMusic: Bool {
        switch self {
        case .unavailable: false
        case .keysOnly, .clip, .full: true
        }
    }

    var title: String {
        switch self {
        case .keysOnly: "仅音乐与琴键"
        case .clip: "有动作片段"
        case .full: "有完整长度动作"
        case .unavailable: "演出不可用"
        }
    }

    var detail: String? {
        switch self {
        case let .clip(range):
            let start = range.lowerBound.formatted(.number.precision(.fractionLength(0...2)))
            let end = range.upperBound.formatted(.number.precision(.fractionLength(0...2)))
            return "\(start)–\(end) 秒，不是整曲。"
        case let .unavailable(issue): return issue
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .keysOnly: "pianokeys"
        case .clip, .full: "figure.seated.side"
        case .unavailable: "exclamationmark.circle"
        }
    }

    static func inspect(_ entry: RecitalCatalog.Entry, using loader: RecitalArchiveLoader) async throws -> Self {
        let program = try await loader.load(entry)
        if let motion = program.researchMotion {
            return motion.window == 0...program.duration ? .full : .clip(motion.window)
        }
        return program.spatial != nil ? .full : .keysOnly
    }
}
