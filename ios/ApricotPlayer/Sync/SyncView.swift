import SwiftUI

/// Desktop sync through Google Drive or a folder in Files. Pushed inside the settings stack.
struct SyncView: View {
    @Environment(Library.self) private var library
    @State private var model = SyncModel()

    var body: some View {
        List {
            DriveEntrySection()
            SyncFolderSection(model: model)
            SyncImportSection(model: model)
            if model.hasBackup { SyncUndoSection(model: model) }
        }
        .navigationTitle("Sinhronizacija")
        .task { await model.load() }
        .sheet(item: $model.preview, onDismiss: model.previewClosed) { preview in
            NavigationStack {
                SyncPreviewView(model: model, preview: preview)
            }
            .environment(library)
        }
        .sheet(item: $model.locked, onDismiss: model.unlockClosed) { files in
            NavigationStack {
                SyncUnlockView(model: model, files: files)
            }
            .environment(library)
        }
        .alert(model.notice?.title ?? "", item: $model.notice) { _ in
        } message: { notice in
            Text(notice.message)
        }
    }
}

#Preview {
    @Previewable @State var library = Library()
    NavigationStack { SyncView() }
        .environment(library)
        .environment(DriveSyncModel(library: library, player: Player(library: library), configuration: nil))
}
