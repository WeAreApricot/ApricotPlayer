import SwiftUI

struct EpisodesView: View {
    let series: IPTVChannel
    let session: IPTVSession
    @State private var seasons: [EpisodeSeason] = []
    @State private var phase = LoadPhase.idle

    var body: some View {
        List {
            ForEach(seasons) { season in
                Section("Sezona \(season.id)") {
                    ForEach(season.episodes) { TrackRow(track: $0.track) }
                }
            }
            LoadStateSection(phase: phase, isEmpty: seasons.isEmpty, emptyText: "Ponudnik za to serijo nima epizod", retry: load)
        }
        .navigationTitle(IPTVChannel.shown(series.name))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if phase == .idle { await load() } }
    }

    private func load() async {
        phase = .loading
        do {
            let episodes = try await session.episodes(of: series)
            seasons = EpisodeSeason.seasons(episodes, of: series, in: session.source)
            phase = .loaded
        } catch is CancellationError {
            phase = seasons.isEmpty ? .idle : .loaded
        } catch {
            phase = .failed((error as? IPTVError ?? .connection).localizedDescription)
        }
    }
}
