import SwiftUI

struct TrackRow: View {
    let track: Track
    var context: [Track] = []
    var index: Int = 0
    var voiceOverFocusChanged: ((Bool) -> Void)?
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @State private var adding = false
    @State private var tools = false
    @State private var details = false
    @AccessibilityFocusState(for: .voiceOver) private var focused: Bool
    private var favorite: Bool { library.favorites.contains { $0.id == track.id } }
    private var later: Bool { library.later.contains { $0.id == track.id } }

    private var symbol: String {
        if player.current?.id == track.id { return player.isPlaying ? "waveform" : "pause.circle" }
        switch track.kind {
        case .radio: return "radio"
        case .iptv: return "tv"
        case .episode: return "mic"
        case .audioVault: return "audiodescription"
        case .direct: return "link"
        case .file: return "music.note"
        }
    }

    private var detail: String {
        var parts = [track.subtitle]
        if let position = library.positions[track.id], position > 0 {
            parts.append(PlaybackTime.clock(position))
        } else if let duration = track.duration {
            parts.append(PlaybackTime.clock(duration))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack {
            Button {
                if context.indices.contains(index), context[index].id == track.id {
                    player.playAll(context, startingAt: index)
                } else { player.play(track) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).frame(width: 26).foregroundStyle(.tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title).font(.body).multilineTextAlignment(.leading)
                        if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityFocused($focused)
            .onChange(of: focused) { _, value in
                // The row owns its sheets and must stay mounted until dismissal.
                if value || !(adding || tools || details) { voiceOverFocusChanged?(value) }
            }
            .accessibilityActions { actions }
            .accessibilityHint("Predvaja posnetek")
            Menu { actions } label: {
                Label("Več dejanj za \(track.title)", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityHidden(true)
        }
        .contextMenu { actions }
        .sheet(isPresented: $adding, onDismiss: { focused = true }) { AddToPlaylistView(track: track) }
        .sheet(isPresented: $details, onDismiss: { focused = true }) { LocalFileView(track: track) }
        .sheet(isPresented: $tools, onDismiss: { focused = true }) {
            NavigationStack {
                TrackToolsView(track: track)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zapri") { tools = false } } }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Predvajaj naslednje", systemImage: "text.insert") { player.enqueue(track, next: true) }
        Button("Dodaj v vrsto", systemImage: "text.append") { player.enqueue(track, next: false) }
        Button(favorite ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene", systemImage: favorite ? "heart.slash" : "heart") { library.toggleFavorite(track) }
        Button(later ? "Odstrani s seznama za pozneje" : "Poslušaj pozneje", systemImage: "clock") { library.toggleLater(track) }
        Button("Dodaj na seznam", systemImage: "text.badge.plus") { adding = true }
        if (try? DownloadPolicy.medium(for: track)) != nil, downloads.localURL(for: track) == nil {
            Button("Prenesi", systemImage: "arrow.down.circle") { downloads.start(track) }
        }
        if track.kind == .file {
            Button("Preimenuj ali deli datoteko", systemImage: "doc") { details = true }
        }
        if !track.isLive {
            Button("Orodja in prepis", systemImage: "waveform") { tools = true }
        }
    }
}
