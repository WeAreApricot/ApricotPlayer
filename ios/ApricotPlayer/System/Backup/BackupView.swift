import SwiftUI

struct BackupView: View {
    private enum Command { case export, open, undo }

    @Environment(AppSession.self) private var session
    @Environment(DriveSyncModel.self) private var drive
    @State private var model = BackupModel()
    @State private var isOpening = false
    @State private var isConfirmingUndo = false
    @AccessibilityFocusState private var focus: Command?

    private var stores: PhoneStores { PhoneStores(session: session) }

    var body: some View {
        Form {
            Section {
                Button("Naredi varnostno kopijo", systemImage: "square.and.arrow.up") { Task { await model.prepare(stores) } }
                    .accessibilityFocused($focus, equals: .export)
            } footer: {
                Text("Kopija vsebuje knjižnico, položaje, zaznamke, sezname, podkaste, radijske postaje, pametne sezname in nastavitve. V njej ni gesel, zasebnih naslovov, virov IPTV in samih zvočnih datotek.")
            }
            Section {
                Button("Obnovi iz kopije", systemImage: "arrow.counterclockwise") { isOpening = true }
                    .accessibilityFocused($focus, equals: .open)
                if model.canUndo {
                    Button("Razveljavi zadnjo obnovitev", systemImage: "arrow.uturn.backward") { isConfirmingUndo = true }
                        .accessibilityFocused($focus, equals: .undo)
                        .confirmationDialog("Vrnem stanje pred zadnjo obnovitvijo?", isPresented: $isConfirmingUndo, titleVisibility: .visible) {
                            Button("Vrni prejšnje stanje", role: .destructive) { Task { await model.undo(in: stores, drive: drive) } }
                        } message: {
                            Text("Spremembe, ki so nastale po obnovitvi, se umaknejo.")
                        }
                }
            } footer: {
                Text("Najprej vidiš, kaj je v kopiji. Nič se ne spremeni, dokler obnovitve ne potrdiš.")
            }
            if let work = model.work, work != .restoring { Section { ProgressView(title(of: work)) } }
        }
        .disabled(model.work != nil)
        .navigationTitle("Varnostna kopija")
        .onAppear(perform: model.refresh)
        .fileExporter(isPresented: $model.document.isPresent, document: model.document, contentTypes: [.json],
                      defaultFilename: model.document?.name, onCompletion: exported, onCancellation: { focus = .export })
        .fileImporter(isPresented: $isOpening, allowedContentTypes: [.json], allowsMultipleSelection: false, onCompletion: open, onCancellation: { focus = .open })
        .sheet(item: $model.preview, onDismiss: previewClosed) { preview in
            NavigationStack { RestorePreviewView(preview: preview, model: model, stores: stores) }
        }
        .alert(model.notice?.title ?? "", item: $model.notice) { _ in
        } message: { notice in
            Text(notice.message)
        }
    }

    private func title(of work: BackupModel.Work) -> LocalizedStringKey {
        switch work {
        case .exporting: "Pripravljam kopijo"
        case .reading: "Berem kopijo"
        case .restoring, .undoing: "Obnavljam podatke"
        }
    }

    private func exported(_ result: Result<URL, any Error>) {
        focus = .export
        model.exported(result)
    }

    private func open(_ result: Result<[URL], any Error>) {
        focus = .open
        let selection = result.flatMap { urls -> Result<URL, any Error> in
            guard let url = urls.first else { return .failure(BackupError.notABackup) }
            return .success(url)
        }
        Task { await model.open(selection, stores: stores) }
    }

    private func previewClosed() {
        focus = .open
        model.previewClosed()
    }
}
