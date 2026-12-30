import SwiftUI

struct SyncImportSection: View {
    @Environment(Library.self) private var library
    let model: SyncModel
    @State private var isChoosingFiles = false

    var body: some View {
        Section {
            Button("Uvozi datoteke z računalnika", systemImage: "square.and.arrow.down", action: chooseFiles)
                .fileImporter(
                    isPresented: $isChoosingFiles, allowedContentTypes: [.json, .data],
                    allowsMultipleSelection: true, onCompletion: chosen
                )
        } footer: {
            Text("Izbereš lahko posamezne datoteke JSON iz mape ApricotPlayerja ali varnostno kopijo .apricot. Za šifrirano kopijo potrebuješ geslo ali obnovitveni ključ. Izvirne datoteke ostanejo nespremenjene.")
        }
    }

    private func chooseFiles() { isChoosingFiles = true }
    private func chosen(_ result: Result<[URL], any Error>) {
        Task { await model.importFiles(result, library: library) }
    }
}
