import SwiftUI

/// Rarer commands for a recording. They are here, so the actions of a row stay short.
struct MoreActionsView: View {
    let track: Track
    /// Only where the row lacks this command. Elsewhere it can remove the row, and this sheet with it.
    let offersLater: Bool
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingFile = false
    @AccessibilityFocusState private var isFileFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section(track.title) {
                    if offersLater {
                        let isLater = library.later.contains { $0.id == track.id }
                        Button(isLater ? "Odstrani s seznama za pozneje" : "Poslušaj pozneje", systemImage: "clock") { library.toggleLater(track) }
                    }
                    if !track.isLive {
                        NavigationLink { LyricsView(track: track) } label: { Label("Besedilo pesmi", systemImage: "music.microphone") }
                        NavigationLink { TempoView(track: track) } label: { Label("Tempo", systemImage: "metronome") }
                        NavigationLink { TrackToolsView(track: track) } label: { Label("Orodja in prepis", systemImage: "waveform") }
                    }
                    if track.kind == .file {
                        Button("Podatki o datoteki", systemImage: "info.circle") { isShowingFile = true }
                            .accessibilityFocused($isFileFocused)
                    }
                }
            }
            .navigationTitle("Več dejanj")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zapri") { dismiss() } }
            }
            .sheet(isPresented: $isShowingFile, onDismiss: { isFileFocused = true }) { LocalFileView(track: track) }
        }
    }
}
