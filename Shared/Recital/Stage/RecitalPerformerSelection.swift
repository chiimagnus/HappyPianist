import Foundation
import Library
import Observation
import RecitalAssets
import ScorePreparation

@MainActor
@Observable
final class RecitalPerformerSelection {
    @MainActor
    struct Presentation: Identifiable {
        nonisolated let id = UUID()
        let session: RecitalSession
        let roleID: UUID?
        var initialArchive: RecitalCatalog.Entry?
        var seatWarning: RecitalSeatFit.Failure?

        var loader: RecitalArchiveLoader { session.loader }

        init(role: RecitalPerformerLibrary.Role? = nil) {
            roleID = role?.id
            session = RecitalSession(loader: RecitalPerformerSelection.makeLoader(role: role))
        }

        init(session: RecitalSession) {
            self.session = session
            roleID = nil
            initialArchive = nil
        }
    }

    private static let selectionKey = "recital.performerID"
    @ObservationIgnored private let library: RecitalPerformerLibrary
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var operation: Task<Void, Never>?
    private(set) var isReady = false
    private(set) var presentation: Presentation
    private(set) var roles: [RecitalPerformerLibrary.Role] = []
    private(set) var bundledTitle = "内置人物"
    private(set) var isChanging = false
    var poseWarning: String? { presentation.seatWarning?.localizedDescription }
    var presentsImporter = false
    var requiresPerformerBinding = false
    var errorMessage: String?

    init(presentation: Presentation = Presentation(), library: RecitalPerformerLibrary = .init(),
         defaults: UserDefaults = .standard) {
        self.presentation = presentation
        self.library = library
        self.defaults = defaults
    }

    func restore() async {
        guard !isReady, !isChanging else { return }
        isChanging = true
        defer { isChanging = false }
        do {
            bundledTitle = try await presentation.loader.loadStage().configuration.performer.title
            let contents = try await library.load()
            try Task.checkCancellation()
            roles = contents.roles
            if contents.hasDamage { errorMessage = RecitalPerformerLibrary.Failure.damagedLibrary.localizedDescription }
            if let saved = defaults.string(forKey: Self.selectionKey) {
                if let role = roles.first(where: { $0.id.uuidString == saved }) {
                    try await prepareAndActivate(role: role)
                } else {
                    errorMessage = RecitalPerformerLibrary.Failure.damagedLibrary.localizedDescription
                }
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        isReady = true
    }

    @discardableResult
    func select(_ role: RecitalPerformerLibrary.Role?) -> Task<Void, Never>? {
        guard presentation.roleID != role?.id else { return nil }
        return performChange {
            try await self.prepareAndActivate(role: role)
        }
    }

    @discardableResult
    func importRole(from source: URL, requiresBinding: Bool = false, activateOnSuccess: Bool = true,
                    onFailure: (@MainActor (String) -> Void)? = nil) -> Task<Void, Never>? {
        performChange(onFailure: onFailure) {
            let role = try await self.library.prepareImport(from: source, requiresBinding: requiresBinding)
            do {
                let next = try await self.prepare(role: role)
                do {
                    try await self.library.commit(role)
                } catch {
                    await next.session.retire()
                    throw error
                }
                self.roles.append(role)
                self.roles.sort { $0.profile.title.localizedStandardCompare($1.profile.title) == .orderedAscending }
                if activateOnSuccess {
                    await self.activate(next)
                } else {
                    await next.session.retire()
                }
            } catch {
                await self.library.discardUncommitted(role)
                throw error
            }
        }
    }

    /// Preview selections are transient. This is called only after an explicit
    /// request to use the selected performer in a recital.
    func activateForRecital(roleID: UUID?) async -> Bool {
        guard isReady, !isChanging else { return false }
        if roleID != presentation.roleID {
            let role = roles.first { $0.id == roleID }
            guard roleID == nil || role != nil else { return false }
            await select(role)?.value
        }
        return !Task.isCancelled && presentation.roleID == roleID
    }

    func previewLoader(roleID: UUID?) throws -> RecitalArchiveLoader {
        guard let roleID else { return Self.makeLoader(role: nil) }
        guard let role = roles.first(where: { $0.id == roleID }) else {
            throw RecitalPerformerLibrary.Failure.damagedLibrary
        }
        return Self.makeLoader(role: role)
    }

    private static func makeLoader(role: RecitalPerformerLibrary.Role?) -> RecitalArchiveLoader {
        RecitalArchiveLoader(rootURL: Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"),
            preparation: ScorePreparationService(), stageConfigurationURL: RecitalStageResources.bundledConfigurationURL,
            performerOverride: role?.performer, localRootURL: try? SongLibraryPaths().rootDirectoryURL())
    }

    func cancelChange() {
        operation?.cancel()
    }

    private func performChange(onFailure: (@MainActor (String) -> Void)? = nil,
                               _ change: @escaping @MainActor () async throws -> Void) -> Task<Void, Never>? {
        guard isReady, !isChanging else { return nil }
        isChanging = true
        errorMessage = nil
        let task = Task {
            defer {
                operation = nil
                isChanging = false
            }
            do {
                try Task.checkCancellation()
                try await change()
            } catch is CancellationError {
                return
            } catch {
                if let onFailure { onFailure(error.localizedDescription) }
                else { errorMessage = error.localizedDescription }
            }
        }
        operation = task
        return task
    }

    private func prepare(role: RecitalPerformerLibrary.Role?) async throws -> Presentation {
        var next = Presentation(role: role)
        next.session.present(next.id)
        do {
            next.seatWarning = try await next.session.acquireStage(owner: next.id).seatWarning
            return next
        } catch {
            await next.session.retire()
            if role?.verified != nil, !(error is CancellationError), !(error is RecitalPerformerPackage.Issue) {
                throw PerformerBindingFeedback(error: error)
            }
            throw error
        }
    }

    private func prepareAndActivate(role: RecitalPerformerLibrary.Role?) async throws {
        let next = try await prepare(role: role)
        guard !Task.isCancelled else {
            await next.session.retire()
            throw CancellationError()
        }
        await activate(next)
    }

    private func activate(_ prepared: Presentation) async {
        var next = prepared
        let previous = presentation.session
        next.initialArchive = previous.requestedArchive
        next.session.acceptPreparation(from: previous)
        await previous.retire()
        presentation = next
        defaults.set(next.roleID?.uuidString, forKey: Self.selectionKey)
    }
}

private struct PerformerBindingFeedback: LocalizedError {
    let error: any Error

    var errorDescription: String? {
        "人物未通过实际舞台验证。请用当前 USDZ、rig.json 和本 App 的钢琴重新生成绑定证明。\n\(error)"
    }
}
