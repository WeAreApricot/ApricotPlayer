import SwiftUI
import UIKit

struct SongHistoryView: View {
    @State private var history = SongHistory.shared
    @State private var isClearing = false
    @Environment(Player.self) private var player

    var body: some View {
        ReturningList(rowIDs: history.songs.map(\.id)) { navigator in
            ForEach(history.songs) { song in
                Button { copy(song) } label: {
                    VStack(alignment: .leading) {
                        Text(song.title)
                        Text("\(song.station.title), \(song.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .tint(.primary)
                .accessibilityHint("Kopira naslov skladbe")
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button("Predvajaj postajo", systemImage: "play.fill") { player.play(song.station) }.tint(.blue)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Odstrani iz zgodovine", systemImage: "trash") {
                        navigator.willRemove(song.id)
                        history.remove(song)
                        BroadcastAnnouncement.post(String(localized: "Skladba je odstranjena iz zgodovine."))
                    }
                    .tint(.red)
                }
                .accessibilityFocused(navigator.focus, equals: song.id)
            }
            if history.songs.isEmpty {
                ContentUnavailableView(
                    "Zgodovina skladb je prazna", systemImage: "music.note.list",
                    description: Text("Tu so skladbe postaj, ki med predvajanjem pošiljajo naslove."))
            }
        } screen: { (_: String) in
            EmptyView()
        }
        .navigationTitle("Zgodovina skladb")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !history.songs.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Počisti zgodovino skladb", systemImage: "trash") { isClearing = true }
                }
            }
        }
        .alert("Počistim zgodovino skladb?", isPresented: $isClearing) {
            Button("Počisti", role: .destructive) {
                history.clear()
                BroadcastAnnouncement.post(String(localized: "Zgodovina skladb je počiščena."))
            }
            Button("Prekliči", role: .cancel) {}
        }
    }

    private func copy(_ song: Song) {
        UIPasteboard.general.string = song.title
        BroadcastAnnouncement.post(String(localized: "Naslov skladbe je kopiran."))
    }
}
