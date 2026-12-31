import SwiftUI

struct SyncFolderSection: View {
    @Environment(Library.self) private var library
    let model: SyncModel
    @State private var isChoosingFolder = false

    var body: some View {
        Section {
            if let name = model.state.folderName {
                LabeledContent("Mapa", value: name)
                if let date = model.state.lastSync {
                    LabeledContent("Zadnjič končano") {
                        Text(date, format: .dateTime.day().month().year().hour().minute())
                    }
                }
                Button("Preglej spremembe", systemImage: "arrow.triangle.2.circlepath", action: review)
            }
            Button(
                model.state.folderName == nil ? "Izberi mapo" : "Izberi drugo mapo",
                systemImage: "folder", action: chooseFolder
            )
            .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder], onCompletion: chosen)
            if model.isWorking { ProgressView("Pripravljam podatke") }
        } header: {
            Text("Računalnik")
        } footer: {
            Text("Izberi mapo s podatki ApricotPlayerja ali njeno kopijo v iCloud Drive oziroma omrežni mapi. Prej zapri ApricotPlayer na računalniku. Pred zapisom boš videl vse spremembe. Prazna mapa prejme izvoz iz iPhona.")
        }
    }

    private func chooseFolder() { isChoosingFolder = true }
    private func review() { Task { await model.review(library: library) } }
    private func chosen(_ result: Result<URL, any Error>) {
        Task { await model.choose(result, library: library) }
    }
}
