import AppIntents

/// Ten is the most iOS allows. Siri does not speak Slovenian, so every command also has an English phrase.
struct ApricotShortcuts: AppShortcutsProvider {
    static let shortcutTileColor = ShortcutTileColor.orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ResumeListeningIntent(),
            phrases: ["Nadaljuj \(.applicationName)", "Resume \(.applicationName)", "Continue listening in \(.applicationName)"],
            shortTitle: "Nadaljuj", systemImageName: "play.fill")
        AppShortcut(
            intent: TogglePlaybackIntent(),
            phrases: ["Predvajaj ali ustavi \(.applicationName)", "Play or pause \(.applicationName)", "Pause \(.applicationName)"],
            shortTitle: "Predvajaj ali ustavi", systemImageName: "playpause.fill")
        AppShortcut(
            intent: SkipForwardIntent(),
            phrases: ["Preskoči naprej v \(.applicationName)", "Skip forward in \(.applicationName)"],
            shortTitle: "Preskoči naprej", systemImageName: "goforward")
        AppShortcut(
            intent: SkipBackIntent(),
            phrases: ["Preskoči nazaj v \(.applicationName)", "Skip back in \(.applicationName)"],
            shortTitle: "Preskoči nazaj", systemImageName: "gobackward")
        AppShortcut(
            intent: AddBookmarkIntent(),
            phrases: ["Dodaj zaznamek v \(.applicationName)", "Add a bookmark in \(.applicationName)"],
            shortTitle: "Dodaj zaznamek", systemImageName: "bookmark.fill")
        AppShortcut(
            intent: SleepTimerIntent(),
            phrases: ["Nastavi časovnik spanja v \(.applicationName)", "Set a sleep timer in \(.applicationName)"],
            shortTitle: "Časovnik spanja", systemImageName: "moon.fill")
        AppShortcut(
            intent: PlayLatestEpisodeIntent(),
            phrases: [
                "Predvajaj najnovejšo epizodo \(\.$podcast) v \(.applicationName)",
                "Play the latest episode of \(\.$podcast) in \(.applicationName)", "Play the latest episode in \(.applicationName)",
            ],
            shortTitle: "Najnovejša epizoda", systemImageName: "mic.fill")
        AppShortcut(
            intent: PlayStationIntent(),
            phrases: [
                "Predvajaj postajo \(\.$station) v \(.applicationName)",
                "Play the station \(\.$station) in \(.applicationName)", "Play radio in \(.applicationName)",
            ],
            shortTitle: "Radijska postaja", systemImageName: "radio")
        AppShortcut(
            intent: PlayPlaylistIntent(),
            phrases: [
                "Predvajaj seznam \(\.$playlist) v \(.applicationName)",
                "Play the playlist \(\.$playlist) in \(.applicationName)", "Play a playlist in \(.applicationName)",
            ],
            shortTitle: "Seznam predvajanja", systemImageName: "music.note.list")
        AppShortcut(
            intent: OpenSectionIntent(),
            phrases: ["Odpri \(\.$section) v \(.applicationName)", "Open \(\.$section) in \(.applicationName)"],
            shortTitle: "Odpri razdelek", systemImageName: "square.grid.2x2")
    }
}
