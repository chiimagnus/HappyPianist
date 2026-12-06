import RealityKit
import SwiftUI

struct RecitalSpaceView: View {
    let session: RecitalSession
    let appState: AppState
    @State private var spaceClaim: AppState.ImmersiveSpaceClaim?
    @State private var container = Entity()
    @State private var runtime: RecitalSpatialRuntime?
    @State private var presentationID: UUID?

    var body: some View {
        RealityView { content in
            content.add(container)
        }
        .onChange(of: session.spatialViewpoint) { _, viewpoint in
            runtime?.setViewpoint(viewpoint)
        }
        .task(id: [session.program.map { _ in session.spatialProgramID }, spaceClaim?.generation, presentationID]) {
            runtime?.stop()
            runtime = nil
            guard let spaceClaim, appState.immersiveSpaceClaim == spaceClaim,
                  let presentationID, session.windowPresentationID == presentationID,
                  let program = session.program, program.spatial != nil else { return }
            let identity = session.spatialProgramID
            var pending: RecitalSpatialRuntime?
            do {
                let next = try RecitalSpatialRuntime(program: program, session: session)
                pending = next
                runtime = next
                try await next.load()
                try Task.checkCancellation()
                guard runtime === next,
                      session.spatialProgramID == identity,
                      session.windowPresentationID == presentationID,
                      appState.immersiveSpaceClaim == spaceClaim else {
                    next.stop()
                    return
                }
                container.addChild(next.root)
                session.spatialError = nil
            } catch is CancellationError {
                pending?.stop()
            } catch {
                pending?.stop()
                guard !Task.isCancelled, session.spatialProgramID == identity,
                      session.windowPresentationID == presentationID,
                      appState.immersiveSpaceClaim == spaceClaim else { return }
                session.spatialError = error.localizedDescription
                session.suspend(window: presentationID)
            }
        }
        .onAppear {
            guard let claim = appState.immersiveSpaceClaim, claim.id == WindowID.recitalSpace else { return }
            spaceClaim = claim
            presentationID = session.windowPresentationID
            session.spatialState = .open
        }
        .onDisappear {
            runtime?.stop()
            runtime = nil
            container.children.removeAll()
            guard let claim = spaceClaim else { return }
            if appState.immersiveSpaceClaim == claim {
                appState.releaseImmersiveSpace(claim)
                if let presentationID, session.windowPresentationID == presentationID {
                    session.spatialState = .closed
                    session.suspend(window: presentationID)
                }
            }
            spaceClaim = nil
        }
    }
}
