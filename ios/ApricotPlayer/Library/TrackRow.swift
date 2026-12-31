import SwiftUI

struct TrackRow: View {
    let track: Track
    var playbackButton = false
    var context: [Track] = []
    var index: Int = 0
    var voiceOverFocusChanged: ((Bool) -> Void)?
    /// Replaces the subtitle in lists that already say it.
    var note: String?
    /// Set by lists of imported files, which can also move and delete them.
    var manage: ((FileCommand) -> Void)?
    /// Set by lists sorted by tempo.
    var tempo: TrackRowTempo?
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @State private var adding = false
    @State private var showsMore = false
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
        var parts = [note ?? track.subtitle]
        if let tempo { parts.insert(tempo.text ?? String(localized: "tempo ni znan"), at: 0) }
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
                if playbackButton, player.current?.id == track.id {
                    player.toggle()
                } else if context.indices.contains(index), context[index].id == track.id {
                    player.playAll(context, startingAt: index)
                } else { player.play(track) }
            } label: {
                Group {
                    if playbackButton {
                        let playing = player.current?.id == track.id && player.isPlaying
                        Label(playing ? "Premor" : "Predvajaj", systemImage: playing ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: symbol).frame(width: 26).foregroundStyle(.tint).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.title).font(.body).multilineTextAlignment(.leading)
                                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityFocused($focused)
            .onChange(of: focused) { _, value in
                // The row owns its sheets and must stay mounted until dismissal.
                if value || !(adding || showsMore) { voiceOverFocusChanged?(value) }
            }
            .accessibilityActions { actions }
            .accessibilityHint(playbackButton ? Text("") : Text("Predvaja posnetek"))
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
        .sheet(isPresented: $showsMore, onDismiss: closeMore) { MoreActionsView(track: track, offersLater: manage != nil) }
    }

    private func closeMore() {
        focused = true
        // The tempo could have been corrected there.
        tempo?.reload()
    }

    @ViewBuilder private var actions: some View {
        Button("Predvajaj naslednje", systemImage: "text.insert") { player.enqueue(track, next: true) }
        Button("Dodaj v vrsto", systemImage: "text.append") { player.enqueue(track, next: false) }
        Button(favorite ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene", systemImage: favorite ? "heart.slash" : "heart") { library.toggleFavorite(track) }
        // Lists of files have more commands of their own, so this one is under "Več dejanj" there.
        if manage == nil {
            Button(later ? "Odstrani s seznama za pozneje" : "Poslušaj pozneje", systemImage: "clock") { library.toggleLater(track) }
        }
        Button("Dodaj na seznam", systemImage: "text.badge.plus") { adding = true }
        if (try? DownloadPolicy.medium(for: track)) != nil, downloads.localURL(for: track) == nil {
            Button("Prenesi", systemImage: "arrow.down.circle") { downloads.start(track) }
        }
        if QuickPreview.supports(track) {
            let isPreviewed = QuickPreview.shared.trackID == track.id
            Button(isPreviewed ? "Ustavi predogled" : "Hiter predogled", systemImage: isPreviewed ? "stop.circle" : "waveform.badge.magnifyingglass") {
                QuickPreview.shared.toggle(track, player: player)
            }
        }
        if let tempo, tempo.text != nil {
            Button("Napačen tempo", systemImage: "metronome", action: tempo.correct)
        }
        if !track.isLive {
            Button("Več dejanj", systemImage: "ellipsis") { showsMore = true }
        }
        if let manage {
            Button("Premakni v mapo", systemImage: "folder") { manage(.move) }
            Button("Izberi več datotek", systemImage: "checkmark.circle") { manage(.select) }
            Button("Izbriši datoteko", systemImage: "trash", role: .destructive) { manage(.delete) }
        }
    }
}
