import SwiftUI

struct TranscriptSearchView: View {
    @Environment(Player.self) private var player
    let query: String
    /// Collected only when the search starts, because it covers every podcast episode.
    let tracks: () -> [Track]
    @State private var results = [TranscriptMatch]()
    @State private var searching = true
    private let limit = 100

    var body: some View {
        List {
            if searching {
                ProgressView("Iščem po uvoženih prepisih")
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                Section {
                    ForEach(results.prefix(limit)) { match in
                        Button {
                            player.play(match.track, at: match.cue.start)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(match.cue.text).foregroundStyle(.primary)
                                Text(match.track.title).font(.headline)
                                Text(ToolText.clock(match.cue.start))
                                    .accessibilityLabel(ToolText.spokenTime(match.cue.start))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityHint("Predvaja od te vrstice.")
                    }
                } footer: {
                    if results.count > limit { Text("Prikazanih je prvih 100 zadetkov. Za manj zadetkov vnesi daljši izraz.") }
                }
            }
        }
        .navigationTitle("Uvoženi prepisi")
        .task(id: query) {
            // The task also runs again when the user returns to this tab.
            guard searching, let hits = try? await TranscriptStore().search(query, tracks: tracks(), limit: limit + 1),
                  !Task.isCancelled else { return }
            results = hits
            searching = false
            let count = min(hits.count, limit)
            AccessibilityNotification.Announcement(count == 0 ? String(localized: "Ni zadetkov") : String(localized: "Število zadetkov: \(count)")).post()
        }
    }
}
