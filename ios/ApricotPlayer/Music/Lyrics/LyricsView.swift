import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    let track: Track
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var model = LyricsModel()
    @State private var file: LocalFile?
    @State private var isImporting = false
    @State private var isSearching = false
    @State private var isConfirmingRemoval = false
    /// Focus and speech wait until the search screen is closed.
    @State private var hasNewLyrics = false
    @AppStorage(LyricsPositionTracker.readsLinesKey) private var readsLines = false
    @AccessibilityFocusState private var focusedLine: Int?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if model.isLoading {
                    ProgressView("Odpiram besedilo")
                } else if model.lines.isEmpty {
                    Section {
                        Text("Ta posnetek na napravi nima besedila.")
                        Button("Poišči na spletu", systemImage: "magnifyingglass") { isSearching = true }
                        Button("Uvozi datoteko LRC ali TXT", systemImage: "square.and.arrow.down") { isImporting = true }
                    } footer: {
                        Text("Splet se uporabi samo, če izbereš iskanje. Pred tem vidiš, kaj bo poslano.")
                    }
                } else {
                    if model.isTimed {
                        Section {
                            Toggle("Sproti beri vrstice", isOn: $readsLines)
                        } footer: {
                            Text("Vrstice med predvajanjem bere VoiceOver.")
                        }
                    }
                    Section {
                        ForEach(model.lines) { line in
                            LyricsLineRow(line: line, model: model) { player.play(track, at: $0) }
                                .accessibilityFocused($focusedLine, equals: line.id)
                        }
                    } header: {
                        if let lyrics = model.lyrics { Text(lyrics.source.name) }
                    }
                }
            }
            .toolbar {
                if !model.lines.isEmpty {
                    if model.isTimed {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Pojdi na trenutno vrstico", systemImage: "scope") { goToCurrentLine(proxy) }
                                .disabled(model.currentID == nil)
                        }
                    }
                    ToolbarItemGroup(placement: .secondaryAction) {
                        Button("Kopiraj besedilo", systemImage: "doc.on.doc", action: copy)
                        Button("Poišči na spletu", systemImage: "magnifyingglass") { isSearching = true }
                        Button("Uvozi datoteko LRC ali TXT", systemImage: "square.and.arrow.down") { isImporting = true }
                        if model.canRemove {
                            Button("Odstrani shranjeno besedilo", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                        }
                    }
                }
            }
        }
        .background { LyricsPositionTracker(track: track, model: model) }
        .navigationTitle("Besedilo pesmi")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.isLoading { file = await LyricsFile.locate(track, library: library) }
            await model.load(trackID: track.id, file: file)
        }
        .sheet(isPresented: $isSearching, onDismiss: showNewLyrics) {
            LyricsSearchView(track: track, file: file) { found in
                model.keep(found, trackID: track.id)
                hasNewLyrics = true
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: Self.contentTypes, onCompletion: importLyrics)
        .confirmationDialog("Odstranim shranjeno besedilo?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
            Button("Odstrani besedilo", role: .destructive) {
                Task { await model.remove(trackID: track.id, file: file) }
            }
        }
        .alert("Besedila pesmi", isPresented: $model.errorMessage.isPresent) {
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private static var contentTypes: [UTType] {
        // Files providers often label lyrics as plain text or unknown data.
        [UTType(filenameExtension: "lrc"), .plainText].compactMap { $0 }
    }

    private func importLyrics(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url): Task { await model.importFile(url, trackID: track.id) }
        case .failure(let error): model.errorMessage = error.localizedDescription
        }
    }

    private func showNewLyrics() {
        guard hasNewLyrics else { return }
        hasNewLyrics = false
        focusedLine = model.lines.first?.id
    }

    private func copy() {
        UIPasteboard.general.string = model.lines.map(\.text).joined(separator: "\n")
        library.announce(String(localized: "Besedilo je kopirano"))
    }

    private func goToCurrentLine(_ proxy: ScrollViewProxy) {
        guard let id = model.currentID else { return }
        proxy.scrollTo(id, anchor: .center)
        Task {
            // The row has to be on the screen before it can be focused.
            await Task.yield()
            focusedLine = id
        }
    }
}
