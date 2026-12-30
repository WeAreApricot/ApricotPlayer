import SwiftUI

/// Shows exactly what will be sent and sends it only after the button is chosen.
struct LyricsSearchView: View {
    let track: Track
    let file: LocalFile?
    let found: (Lyrics) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var duration: Double?
    @State private var problem: String?
    @State private var search: Task<Void, Never>?
    @AccessibilityFocusState private var isProblemFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Naslov skladbe", text: $title)
                    TextField("Izvajalec", text: $artist)
                    TextField("Album, ni obvezen", text: $album)
                    if let duration { LabeledContent("Trajanje", value: PlaybackTime.spoken(duration)) }
                }
                Section {
                    Button(search == nil ? "Poišči besedilo" : "Prekini iskanje",
                           systemImage: search == nil ? "magnifyingglass" : "stop.circle", action: toggleSearch)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .accessibilityFocused($isProblemFocused)
                    }
                } footer: {
                    Text("Ob iskanju se zgornji podatki pošljejo storitvi LRCLIB (lrclib.net), ki vidi tudi naslov IP tvoje povezave. Posnetek in njegov naslov ostaneta na napravi. Najdeno besedilo se shrani na napravo.")
                }
            }
            .navigationTitle("Besedilo s spleta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } }
            }
        }
        .task { await prepare() }
        .onDisappear { search?.cancel() }
    }

    private func prepare() async {
        guard title.isEmpty else { return }
        let query = await LyricsQuery.suggested(for: track, file: file)
        // The listener may already be typing.
        guard title.isEmpty, artist.isEmpty else { return }
        title = query.title
        artist = query.artist
        album = query.album
        duration = query.duration
    }

    private func toggleSearch() {
        if let search {
            search.cancel()
            self.search = nil
            return
        }
        problem = nil
        let query = LyricsQuery(title: title, artist: artist, album: album, duration: duration)
        search = Task {
            do {
                let lyrics = try await LyricsClient().lyrics(for: query)
                guard !Task.isCancelled else { return }
                found(lyrics)
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                search = nil
                problem = error.localizedDescription
                isProblemFocused = true
            }
        }
    }
}
