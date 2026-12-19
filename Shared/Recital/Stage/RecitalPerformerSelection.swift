import Foundation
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
        var initialSongID: String?
        var seatWarning: RecitalSeatFit.Failure?

        var loader: RecitalArchiveLoader { session.loader }

        init(role: RecitalPerformerLibrary.Role? = nil) {
            roleID = role?.id
            #if os(macOS)
            let localRoot = MacRecitalLibrary.directory
            #else
            let localRoot: URL? = nil
            #endif
            let loader = RecitalArchiveLoader(
                rootURL: Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"),
                preparation: ScorePreparationService(), stageConfigurationURL: RecitalStageResources.bundledConfigurationURL,
                performerOverride: role?.performer, localRootURL: localRoot)
            session = RecitalSession(loader: loader)
        }

        init(session: RecitalSession) {
            self.session = session
            roleID = nil
            initialSongID = nil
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
    func importRole(from source: URL, requiresBinding: Bool = false) -> Task<Void, Never>? {
        performChange {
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
                await self.activate(next)
            } catch {
                await self.library.discardUncommitted(role)
                throw error
            }
        }
    }

    func cancelChange() {
        operation?.cancel()
    }

    private func performChange(_ change: @escaping @MainActor () async throws -> Void) -> Task<Void, Never>? {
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
                errorMessage = error.localizedDescription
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
        next.initialSongID = previous.selectedID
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
