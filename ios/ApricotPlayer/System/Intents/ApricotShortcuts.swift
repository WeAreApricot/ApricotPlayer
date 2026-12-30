import AppIntents

/// Ten is the most iOS allows. AppShortcuts.xcstrings holds the phrases for every language Siri speaks.
struct ApricotShortcuts: AppShortcutsProvider {
    static let shortcutTileColor = ShortcutTileColor.orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ResumeListeningIntent(),
            phrases: ["Nadaljuj \(.applicationName)"],
            shortTitle: "Nadaljuj", systemImageName: "play.fill")
        AppShortcut(
            intent: TogglePlaybackIntent(),
            phrases: ["Predvajaj ali ustavi \(.applicationName)"],
            shortTitle: "Predvajaj ali ustavi", systemImageName: "playpause.fill")
        AppShortcut(
            intent: SkipForwardIntent(),
            phrases: ["Preskoči naprej v \(.applicationName)"],
            shortTitle: "Preskoči naprej", systemImageName: "goforward")
        AppShortcut(
            intent: SkipBackIntent(),
            phrases: ["Preskoči nazaj v \(.applicationName)"],
            shortTitle: "Preskoči nazaj", systemImageName: "gobackward")
        AppShortcut(
            intent: AddBookmarkIntent(),
            phrases: ["Dodaj zaznamek v \(.applicationName)"],
            shortTitle: "Dodaj zaznamek", systemImageName: "bookmark.fill")
        AppShortcut(
            intent: SleepTimerIntent(),
            phrases: ["Nastavi časovnik spanja v \(.applicationName)"],
            shortTitle: "Časovnik spanja", systemImageName: "moon.fill")
        AppShortcut(
            intent: PlayLatestEpisodeIntent(),
            phrases: ["Predvajaj najnovejšo epizodo \(\.$podcast) v \(.applicationName)"],
            shortTitle: "Najnovejša epizoda", systemImageName: "mic.fill")
        AppShortcut(
            intent: PlayStationIntent(),
            phrases: ["Predvajaj postajo \(\.$station) v \(.applicationName)"],
            shortTitle: "Radijska postaja", systemImageName: "radio")
        AppShortcut(
            intent: PlayPlaylistIntent(),
            phrases: ["Predvajaj seznam \(\.$playlist) v \(.applicationName)"],
            shortTitle: "Seznam predvajanja", systemImageName: "music.note.list")
        AppShortcut(
            intent: OpenSectionIntent(),
            phrases: ["Odpri \(\.$section) v \(.applicationName)"],
            shortTitle: "Odpri razdelek", systemImageName: "square.grid.2x2")
    }
}
