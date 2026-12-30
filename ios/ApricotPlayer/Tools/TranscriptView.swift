import SwiftUI
import UniformTypeIdentifiers

struct TranscriptView: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player
    @State private var model = TranscriptModel()
    @State private var isImporting = false
    @State private var isConfirmingRemoval = false
    @State private var clippedCue: TranscriptCue?
    @AccessibilityFocusState private var focusedCue: Int?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if model.isLoading {
                    ProgressView("Odpiram prepis")
                } else if model.cues.isEmpty {
                    Section {
                        Text("Ta posnetek še nima prepisa.")
                        Button("Uvozi SRT ali VTT", systemImage: "square.and.arrow.down", action: showImporter)
                    }
                } else {
                    if model.query.isEmpty {
                        SubtitleSpeechSection(track: track, cues: model.cues)
                    }
                    TranscriptCueList(
                        track: track, model: model, canClip: localFile != nil,
                        focusedCue: $focusedCue, clip: { clippedCue = $0 }
                    )
                }
            }
            .toolbar {
                if !model.cues.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Pojdi na trenutno vrstico", systemImage: "scope") { goToCurrentCue(proxy) }
                            .disabled(player.current?.id != track.id)
                    }
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Zamenjaj prepis", systemImage: "square.and.arrow.down", action: showImporter)
                    }
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Odstrani prepis", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                    }
                }
            }
        }
        .background { TranscriptPositionTracker(track: track, model: model) }
        .navigationTitle("Prepis")
        .searchable(text: $model.query, prompt: "Išči po prepisu")
        .task { await model.load(track: track, localFile: localFile) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: Self.contentTypes, onCompletion: importTranscript)
        .navigationDestination(item: $clippedCue) { ClipView(track: track, start: $0.start, end: $0.end) }
        .confirmationDialog("Odstranim prepis tega posnetka?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
            Button("Odstrani prepis", role: .destructive, action: removeTranscript)
        }
        .alert("Prepisa ni mogoče uporabiti", isPresented: $model.errorMessage.isPresent) {
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private static var contentTypes: [UTType] {
        // Files providers often label subtitles as plain text or unknown data.
        ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) } + [.plainText]
    }

    private var localFile: URL? {
        LocalAudio.url(for: track, library: library, downloads: downloads)
    }

    private func showImporter() {
        isImporting = true
    }

    private func importTranscript(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            SubtitleSpeaker.shared.stop()
            Task { await model.importFile(url, track: track) }
        case .failure(let error):
            model.errorMessage = error.localizedDescription
        }
    }

    private func removeTranscript() {
        SubtitleSpeaker.shared.stop()
        model.remove(track: track)
    }

    private func goToCurrentCue(_ proxy: ScrollViewProxy) {
        let cue = model.cues.last { $0.start <= player.elapsed } ?? model.cues.first
        guard let cue else { return }
        model.query = ""
        Task {
            // A cleared search has to restore the row before it can be shown.
            await Task.yield()
            proxy.scrollTo(cue.id, anchor: .center)
            await Task.yield()
            focusedCue = cue.id
        }
    }
}
