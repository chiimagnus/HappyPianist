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
        let initialSongID: String?

        var loader: RecitalArchiveLoader { session.loader }

        init(role: RecitalPerformerLibrary.Role? = nil, initialSongID: String? = nil) {
            roleID = role?.id
            self.initialSongID = initialSongID
            let loader = RecitalArchiveLoader(
                rootURL: Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"),
                preparation: ScorePreparationService(), stageConfigurationURL: RecitalStageResources.bundledConfigurationURL,
                performerOverride: role?.performer)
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
    var presentsImporter = false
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
                    let restored = try await prepare(role: role)
                    try await activate(restored)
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
            let next = try await self.prepare(role: role)
            try await self.activate(next)
        }
    }

    @discardableResult
    func importRole(from source: URL) -> Task<Void, Never>? {
        performChange {
            let role = try await self.library.prepareImport(from: source)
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
                try await self.activate(next)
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
        let next = Presentation(role: role, initialSongID: presentation.session.selectedID)
        next.session.present(next.id)
        do {
            _ = try await next.session.acquireStage(owner: next.id)
            return next
        } catch {
            await next.session.retire()
            throw error
        }
    }

    private func activate(_ next: Presentation) async throws {
        guard !Task.isCancelled else {
            await next.session.retire()
            throw CancellationError()
        }
        await presentation.session.retire()
        guard !Task.isCancelled else {
            await next.session.retire()
            throw CancellationError()
        }
        presentation = next
        defaults.set(next.roleID?.uuidString, forKey: Self.selectionKey)
    }
}
