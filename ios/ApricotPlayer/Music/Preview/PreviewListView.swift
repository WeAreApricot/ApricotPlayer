import SwiftUI

/// Goes through a list by short random parts. Every part starts with a button, never by moving VoiceOver.
struct PreviewListView: View {
    let tracks: [Track]
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var preview = QuickPreview.shared
    @State private var index = 0
    @AppStorage(PreviewSettings.key) private var seconds = PreviewSettings.standard

    var body: some View {
        NavigationStack {
            List {
                if tracks.indices.contains(index) {
                    let track = tracks[index]
                    Section {
                        VStack(alignment: .leading) {
                            Text(track.title).font(.title2).bold()
                            if !track.subtitle.isEmpty { Text(track.subtitle).foregroundStyle(.secondary) }
                            Text("\(index + 1) od \(tracks.count)").foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
                    Section {
                        Button("Naslednji posnetek", systemImage: "forward.end") { move(by: 1) }
                            .disabled(index + 1 >= tracks.count)
                        Button("Prejšnji posnetek", systemImage: "backward.end") { move(by: -1) }
                            .disabled(index == 0)
                        Button("Predvajaj naključni del", systemImage: "dice", action: start)
                        // Always here, so the focus stays when the part ends by itself.
                        Button("Ustavi predogled", systemImage: "stop.circle", action: preview.stop)
                            .disabled(preview.phase == .idle)
                    }
                    Section {
                        Button("Predvajaj cel posnetek", systemImage: "play.fill", action: playWhole)
                        Button("Dodaj v vrsto", systemImage: "text.append") { player.enqueue(track, next: false) }
                        Button(isFavorite(track) ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene",
                               systemImage: isFavorite(track) ? "heart.slash" : "heart") { library.toggleFavorite(track) }
                    }
                    Section {
                        PreviewLengthStepper(seconds: $seconds)
                    } footer: {
                        Text("Predogled se ne zapiše v zgodovino. Ko ga zapreš, se predvajanje nadaljuje tam, kjer je bilo.")
                    }
                } else {
                    ContentUnavailableView("Ni posnetkov za predogled", systemImage: "waveform")
                }
            }
            .navigationTitle("Predogled seznama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zapri") { dismiss() } }
            }
        }
        .onDisappear(perform: preview.stop)
    }

    private func isFavorite(_ track: Track) -> Bool { library.favorites.contains { $0.id == track.id } }

    private func start() {
        guard tracks.indices.contains(index) else { return }
        preview.play(tracks[index], player: player, inList: true)
    }

    private func move(by step: Int) {
        guard tracks.indices.contains(index + step) else { return }
        index += step
        library.announce(tracks[index].title)
        start()
    }

    private func playWhole() {
        preview.handOver()
        player.playAll(tracks, startingAt: index)
        dismiss()
    }
}
