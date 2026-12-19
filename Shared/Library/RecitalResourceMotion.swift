import Foundation

enum RecitalResourceMotion: Equatable {
    case scoreOnly
    case keysOnly
    case clip(ClosedRange<Double>)
    case full
    case unreadableMotion(String)
    case unavailable(String)

    var hasPreparedMusic: Bool {
        switch self {
        case .scoreOnly, .unavailable: false
        case .keysOnly, .clip, .full, .unreadableMotion: true
        }
    }

    var title: String {
        switch self {
        case .scoreOnly: "仅曲谱 · 尚无可用演出"
        case .keysOnly: "仅音乐与琴键"
        case .clip: "有动作片段"
        case .full: "有完整长度动作"
        case .unreadableMotion: "动作不可用 · 可听音乐"
        case .unavailable: "演出不可用"
        }
    }

    var detail: String? {
        switch self {
        case let .clip(range):
            let start = range.lowerBound.formatted(.number.precision(.fractionLength(0...2)))
            let end = range.upperBound.formatted(.number.precision(.fractionLength(0...2)))
            return "\(start)–\(end) 秒，不是整曲。"
        case let .unreadableMotion(issue), let .unavailable(issue): return issue
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .scoreOnly: "music.note.list"
        case .keysOnly: "pianokeys"
        case .clip, .full: "figure.seated.side"
        case .unreadableMotion, .unavailable: "exclamationmark.circle"
        }
    }

    static func inspect(_ entry: RecitalCatalog.Entry, using loader: RecitalArchiveLoader,
                        motions: RecitalMotionLibrary = .init()) async throws -> Self {
        let program = try await loader.load(entry)
        do {
            if let motion = try await motions.load(for: program) {
                return motion.window == 0...program.duration ? .full : .clip(motion.window)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            return .unreadableMotion(error.localizedDescription)
        }
        return program.spatial != nil ? .full : .keysOnly
    }
}
