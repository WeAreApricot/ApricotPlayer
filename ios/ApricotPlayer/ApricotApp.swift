import SwiftUI

@main
struct ApricotApp: App {
    @UIApplicationDelegateAdaptor(DownloadAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var library: Library
    @State private var player: Player
    @State private var driveSync: DriveSyncModel
    @State private var session: AppSession
    @State private var importer = ImportFlow()
    @State private var downloads = Downloads.shared

    init() {
        let library = Library()
        _library = State(initialValue: library)
        let player = Player(library: library)
        _player = State(initialValue: player)
        _driveSync = State(initialValue: DriveSyncModel(library: library, player: player))
        // Intents also need it when iOS starts the app without a window.
        _session = State(initialValue: AppSession.start(library: library, player: player))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .environment(driveSync)
                .environment(downloads)
                .environment(importer)
                .environment(session)
                .task {
                    await driveSync.start()
                    driveSync.trigger(.opened)
                }
                .onOpenURL { url in
                    if url.isFileURL { importer.receive([url], into: library, player: player, play: true) }
                }
                .onChange(of: scenePhase, initial: true) { _, value in
                    if value == .active { session.becameActive() }
                    if value == .background { PodcastBackgroundRefresh.schedule() }
                    if value != .active {
                        player.savePosition()
                        library.flush()
                    }
                    if value == .background { driveSync.trigger(.closed) }
                    if value == .active { driveSync.trigger(.opened) }
                }
        }
        .commands { PlaybackCommands(player: player) }
        .backgroundTask(.appRefresh(PodcastBackgroundRefresh.identifier)) {
            await AutomaticDownloads.shared.runInBackground(positions: library.positions, current: player.current?.id)
        }
    }
}
