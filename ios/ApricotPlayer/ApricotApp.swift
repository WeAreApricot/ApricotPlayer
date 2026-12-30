import SwiftUI

@main
struct ApricotApp: App {
    @UIApplicationDelegateAdaptor(DownloadAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var library: Library
    @State private var player: Player
    @State private var importer = ImportFlow()
    @State private var downloads = Downloads.shared

    init() {
        let library = Library()
        _library = State(initialValue: library)
        _player = State(initialValue: Player(library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .environment(downloads)
                .environment(importer)
                .onOpenURL { url in
                    if url.isFileURL { importer.receive([url], into: library, player: player, play: true) }
                }
                .onChange(of: scenePhase) { _, value in
                    if value == .background { PodcastBackgroundRefresh.schedule() }
                    if value != .active {
                        player.savePosition()
                        library.flush()
                    }
                }
        }
        .backgroundTask(.appRefresh(PodcastBackgroundRefresh.identifier)) {
            await PodcastBackgroundRefresh.run()
            await MainActor.run {
                for track in PodcastStore.shared.takePendingDownloads() { Downloads.shared.start(track) }
            }
        }
    }
}
