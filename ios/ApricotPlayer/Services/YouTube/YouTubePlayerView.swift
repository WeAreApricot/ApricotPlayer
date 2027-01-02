import SwiftUI

/// YouTube's player with native controls under it. It plays only while this screen is shown.
struct YouTubePlayerView: View {
    @Environment(Player.self) private var audio
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isCovered) private var isCovered
    @Environment(\.verticalSizeClass) private var height
    @State private var player: YouTubePlayer
    @State private var isShown = true
    @State private var isLiked: Bool?
    @State private var adding: YouTubeItem?
    @State private var message: String?

    init(items: [YouTubeItem], startingAt index: Int = 0) {
        _player = State(initialValue: YouTubePlayer(items: items, startingAt: index))
    }

    var body: some View {
        // The layout changes without making a new player.
        let layout = height == .compact ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            YouTubeVideoView(player: player, isActive: isActive)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(minWidth: 200, minHeight: 200)
                .layoutPriority(1)
                .accessibilityElement(children: .contain)
            List {
                Section { controls } footer: {
                    Text("YouTubov predvajalnik je nad temi gumbi. VoiceOver ga prebere za njimi, v njem pa je tudi gumb za preskok oglasa.")
                }
                if let current = player.current { actions(current) }
            }
            // The page lists many suggestions, so VoiceOver reaches the controls before it.
            .accessibilitySortPriority(1)
        }
        .navigationTitle("YouTube")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isShown = true
            player.isActive = adding == nil && !isCovered && scenePhase != .background
            audio.pause()
        }
        .onDisappear {
            isShown = false
            // A hidden screen may not be updated, so it does not wait for `onChange`.
            player.isActive = false
        }
        .onChange(of: isActive, initial: true) { player.isActive = isActive }
        .onChange(of: audio.preferences.advancesAutomatically, initial: true) { _, advances in player.advances = advances }
        // Two things never play at the same time.
        .onChange(of: audio.isPlaying) { if audio.isPlaying { player.pause() } }
        .onChange(of: player.isPlaying) { if player.isPlaying { audio.pause() } }
        .onChange(of: player.phase) { if case .failed(let text) = player.phase { Announcer.post(text, isUrgent: true) } }
        .task(id: player.current?.id) { await loadRating() }
        .sheet(item: $adding) { YouTubePlaylistPicker(video: $0) }
        .errorAlert($message)
        .accessibilityAction(.magicTap) { player.toggle() }
    }

    /// Nothing may play behind another screen, under a sheet or in the background.
    private var isActive: Bool { isShown && adding == nil && !isCovered && scenePhase != .background }

    @ViewBuilder private var controls: some View {
        if let current = player.current {
            VStack(alignment: .leading) {
                Text(current.title.isEmpty ? "YouTube" : current.title).font(.headline)
                if !current.channel.isEmpty { Text(current.channel).foregroundStyle(.secondary) }
                if current.isLive { Text("V živo").foregroundStyle(.secondary) }
                if player.phase == .loading { Text("Nalaganje …").foregroundStyle(.secondary) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        if case .failed(let text) = player.phase { Label(text, systemImage: "exclamationmark.triangle") }
        if player.duration > 0, !player.isLive {
            ServicePosition(
                position: player.position, duration: player.duration, step: Double(audio.preferences.sliderStep),
                seek: player.seek
            )
        }
        Button(player.isPlaying ? "Premor" : "Predvajaj", systemImage: player.isPlaying ? "pause.fill" : "play.fill", action: player.toggle)
        let back = Double(audio.preferences.skipBack), forward = Double(audio.preferences.skipForward)
        if !player.isLive {
            Button("Nazaj \(PlaybackTime.spoken(back))", systemImage: "gobackward") { player.jump(-back) }
            Button("Naprej \(PlaybackTime.spoken(forward))", systemImage: "goforward") { player.jump(forward) }
        }
        if player.hasPrevious || player.hasNext {
            Button("Prejšnja vsebina", systemImage: "backward.end.fill") { move(player.previous) }.disabled(!player.hasPrevious)
            Button("Naslednja vsebina", systemImage: "forward.end.fill") { move(player.next) }.disabled(!player.hasNext)
        }
        if player.rates.count > 1, !player.isLive {
            Picker("Hitrost", selection: Binding(get: { player.rate }, set: player.setRate)) {
                ForEach(player.rates.contains(player.rate) ? player.rates : player.rates + [player.rate], id: \.self) {
                    Text(PlaybackTime.rate($0)).tag($0)
                }
            }
        }
    }

    @ViewBuilder private func actions(_ current: YouTubeItem) -> some View {
        Section {
            if let isLiked {
                Button(isLiked ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene", systemImage: isLiked ? "heart.slash" : "heart") {
                    like(current, !isLiked)
                }
            }
            if YouTubeAPI.shared?.account?.isSignedIn == true {
                Button("Dodaj na seznam", systemImage: "text.badge.plus") { adding = current }
            }
            Link(destination: current.link) { Label("Odpri na YouTubu", systemImage: "arrow.up.right.square") }
            ShareLink(item: current.link)
        }
    }

    private func move(_ step: () -> Void) {
        step()
        if let title = player.current?.title { Announcer.post(title) }
    }

    private func loadRating() async {
        isLiked = nil
        guard let api = YouTubeAPI.shared, api.account?.isSignedIn == true, let current = player.current else { return }
        isLiked = try? await api.isLiked(current)
    }

    private func like(_ video: YouTubeItem, _ value: Bool) {
        Task {
            do {
                try await YouTubeAPI.shared?.like(video, value)
                if player.current?.id == video.id { isLiked = value }
                Announcer.post(value ? String(localized: "Dodano med priljubljene") : String(localized: "Odstranjeno iz priljubljenih"))
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
