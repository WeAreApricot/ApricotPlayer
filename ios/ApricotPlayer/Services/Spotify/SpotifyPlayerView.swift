import SwiftUI

/// What Spotify plays, in the same order of controls as in the player of the iPhone.
struct SpotifyPlayerView: View {
    @Environment(Player.self) private var audio
    @Environment(\.scenePhase) private var scenePhase
    @State private var adding: SpotifyItem?
    private let spotify = SpotifyPlayer.shared

    var body: some View {
        if let account = ServiceAccount.spotify, !account.isSignedIn {
            List { SpotifySignInSection(account: account) }.navigationTitle("Spotify")
        } else {
            player
        }
    }

    private var player: some View {
        Form {
            if let problem = spotify.problem {
                Section {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.triangle")
                    if problem == .spotifyDevice {
                        Link(destination: URL(string: "spotify:")!) { Label("Odpri Spotify", systemImage: "arrow.up.right.square") }
                    }
                }
            }
            Section { controls }
            if let item = spotify.playback?.item { actions(item) }
            devices
        }
        .navigationTitle("Spotify")
        .navigationBarTitleDisplayMode(.inline)
        // Spotify is asked only while this screen is shown.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            async let found: Void = spotify.loadDevices()
            await spotify.follow()
            await found
        }
        .onChange(of: spotify.problem) { if let problem = spotify.problem { Announcer.post(problem.localizedDescription, isUrgent: true) } }
        .onChange(of: spotify.playback?.isPlaying) { if spotify.playback?.isPlaying == true { audio.pause() } }
        .sheet(item: $adding) { SpotifyPlaylistPicker(item: $0) }
        .accessibilityAction(.magicTap) { send(isPlaying ? .pause : .resume) }
    }

    @ViewBuilder private var controls: some View {
        let playback = spotify.playback
        if let playback {
            if let item = playback.item {
                SpotifyNowPlaying(item: item)
            } else if !playback.title.isEmpty {
                Text(playback.title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            if playback.duration > 0 {
                ServicePosition(
                    position: playback.position, duration: playback.duration, step: Double(audio.preferences.sliderStep)
                ) { send(.seek($0)) }
                .disabled(spotify.isChanging)
            }
        } else if spotify.isLoaded {
            Text("V Spotifyju se nič ne predvaja")
        } else {
            ProgressView("Nalaganje …")
        }
        let back = Double(audio.preferences.skipBack), forward = Double(audio.preferences.skipForward)
        control(isPlaying ? "Premor" : "Predvajaj", isPlaying ? "pause.fill" : "play.fill", isPlaying ? .pause : .resume, isPlaying ? "pausing" : "resuming")
        control("Nazaj \(PlaybackTime.spoken(back))", "gobackward", .seek((playback?.position ?? 0) - back), "seeking")
            .disabled(spotify.isChanging)
        control("Naprej \(PlaybackTime.spoken(forward))", "goforward", .seek((playback?.position ?? 0) + forward), "seeking")
            .disabled(spotify.isChanging)
        control("Prejšnja vsebina", "backward.end.fill", .previous, "skipping_prev")
        control("Naslednja vsebina", "forward.end.fill", .next, "skipping_next")
        if let playback {
            Toggle("Naključno", isOn: Binding(get: { playback.isShuffled }, set: { send(.shuffle($0)) }))
                .disabled(playback.disallowed.contains("toggling_shuffle"))
            Picker("Ponavljanje", selection: Binding(get: { playback.repeats }, set: { send(.repeats($0)) })) {
                ForEach(SpotifyPlayback.Repeat.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
    }

    @ViewBuilder private func actions(_ item: SpotifyItem) -> some View {
        Section {
            SpotifySaveButton(item: item)
            Button("Dodaj na seznam", systemImage: "text.badge.plus") { adding = item }
            NavigationLink { SpotifyListView(source: .queue) } label: { Label("Čakalna vrsta", systemImage: "list.bullet") }
            Link(destination: item.link) { Label("Odpri v Spotifyju", systemImage: "arrow.up.right.square") }
            ShareLink(item: item.link)
        }
    }

    private var devices: some View {
        Section("Naprave") {
            ForEach(spotify.devices) { device in
                let isUsed = device.id == spotify.playback?.deviceID
                Button { Task { await spotify.use(device) } } label: {
                    HStack {
                        Label(device.name, systemImage: device.symbol)
                        Spacer()
                        if isUsed { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                }
                .tint(.primary)
                .accessibilityAddTraits(isUsed ? .isSelected : [])
            }
            Button("Osveži naprave", systemImage: "arrow.clockwise") {
                Task {
                    await spotify.loadDevices()
                    Announcer.post(String(localized: "Število: \(spotify.devices.count)"))
                }
            }
        }
    }

    private var isPlaying: Bool { spotify.playback?.isPlaying ?? false }

    /// - Parameter restriction: the name Spotify uses when it does not allow this now.
    private func control(_ title: LocalizedStringResource, _ symbol: String, _ command: SpotifyPlayer.Command, _ restriction: String) -> some View {
        Button { send(command) } label: { Label { Text(title) } icon: { Image(systemName: symbol) } }
            // Without playback, resuming finds a device or asks for one.
            .disabled(spotify.playback?.disallowed.contains(restriction) ?? (command != .resume || !spotify.isLoaded))
    }

    private func send(_ command: SpotifyPlayer.Command) {
        Task { await spotify.send(command) }
    }
}
