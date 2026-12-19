import RecitalAssets
import SwiftUI
import UniformTypeIdentifiers

struct RecitalPerformerMenuItems: View {
    let selection: RecitalPerformerSelection

    var body: some View {
        Group {
            Toggle(selection.bundledTitle, isOn: Binding(
                get: { selection.presentation.roleID == nil },
                set: { if $0 { selection.select(nil) } }
            ))
            ForEach(selection.roles) { role in
                Toggle(role.profile.seatFit == nil ? role.profile.title + " · 坐姿未验证" : role.profile.title, isOn: Binding(
                    get: { selection.presentation.roleID == role.id },
                    set: { if $0 { selection.select(role) } }
                ))
            }
            Divider()
            Button("导入演奏人物…") {
                selection.requiresPerformerBinding = true
                selection.presentsImporter = true
            }
            Button("导入人物预览…") {
                selection.requiresPerformerBinding = false
                selection.presentsImporter = true
            }
        }
        .disabled(!selection.isReady || selection.isChanging)
    }
}

struct RecitalSeatNotice: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("recital.performer.seatWarning")
    }
}

extension View {
    func recitalPerformerImporter(_ selection: RecitalPerformerSelection) -> some View {
        @Bindable var selection = selection
        let formats = RecitalStageConfiguration.staticPerformerModelExtensions.compactMap {
            UTType(filenameExtension: $0)
        }
        return self
            .fileImporter(isPresented: $selection.presentsImporter,
                          allowedContentTypes: selection.requiresPerformerBinding ? [.folder] : formats + [.folder]) { result in
                switch result {
                case let .success(folder): selection.importRole(from: folder, requiresBinding: selection.requiresPerformerBinding)
                case let .failure(error): selection.errorMessage = error.localizedDescription
                }
            }
            .alert("人物", isPresented: Binding(
                get: { selection.errorMessage != nil },
                set: { if !$0 { selection.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { selection.errorMessage = nil }
            } message: {
                Text(selection.errorMessage ?? "")
            }
    }
}
