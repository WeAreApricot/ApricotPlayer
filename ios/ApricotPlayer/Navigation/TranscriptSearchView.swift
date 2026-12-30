import SwiftUI

struct TranscriptSearchView: View {
    @Environment(Player.self) private var player
    let query: String
    let tracks: [Track]
    @State private var results = [TranscriptMatch]()
    @State private var searching = true
    @AccessibilityFocusState private var focus: TranscriptMatch.ID?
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
                        .accessibilityFocused($focus, equals: match.id)
                        .accessibilityHint("Predvaja od te vrstice.")
                    }
                } footer: {
                    if results.count > limit { Text("Prikazanih je prvih 100 zadetkov. Za manj zadetkov vnesi daljši izraz.") }
                }
            }
        }
        .navigationTitle("Uvoženi prepisi")
        .task(id: query) {
            guard let hits = try? await TranscriptStore().search(query, tracks: tracks, limit: limit + 1),
                  !Task.isCancelled else { return }
            results = hits
            searching = false
        }
    }
}
