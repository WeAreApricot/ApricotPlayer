import SwiftUI
import UserNotifications

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ImportFlow.self) private var importer
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("offeredEpisodeNotifications") private var offeredNotifications = false
    @State private var offersNotifications = false
    @State private var tab = AppTab.listen
    @State private var libraryPath: [Destination] = []
    @State private var presentingPlayer = false
    @State private var notice: NoticeTarget?
    @AccessibilityFocusState(for: .voiceOver) private var titleFocus: Bool
    private let podcasts = PodcastStore.shared
    private let requests = OpenRequests.shared

    var body: some View {
        @Bindable var flow = importer
        TabView(selection: $tab) {
            Tab("Poslušaj", systemImage: "headphones", value: .listen) { ListeningHome() }
            Tab("Knjižnica", systemImage: "books.vertical", value: .library) { LibraryHome(path: $libraryPath) }
            Tab("Prenosi", systemImage: "arrow.down.circle", value: .downloads) {
                NavigationStack { DownloadsView() }
            }
            Tab("Iskanje", systemImage: "magnifyingglass", value: .search, role: .search) { GlobalSearch() }
        }
        // Before the sheets, so it does not reach into them.
        .environment(\.isCovered, presentingPlayer || flow.link || flow.picking || notice != nil)
        .playbackBar(isShown: player.current != nil, focus: $titleFocus) { presentingPlayer = true }
        .sheet(isPresented: $presentingPlayer, onDismiss: playerClosed) { PlayerView() }
        .onChange(of: player.presentationRequests) { if player.current != nil { presentingPlayer = true } }
        .sheet(isPresented: $flow.link, onDismiss: openRequest) { LinkEntry() }
        .sheet(item: $notice) { target in
            NavigationStack {
                NoticeTargetView(target: target)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zapri", systemImage: "xmark") { notice = nil } } }
            }
        }
        .fileImporter(isPresented: $flow.picking, allowedContentTypes: flow.mode.types, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importer.receive(urls, into: library, player: player, play: flow.playAfterImport)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .overlay(alignment: .top) {
            if importer.busy {
                ProgressView("Uvažam datoteke").padding().background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .alert("ApricotPlayer", isPresented: Binding(get: { library.message != nil && !presentingPlayer }, set: { if !$0 { library.message = nil } })) {
            Button("V redu") { library.message = nil }
        } message: { Text(library.message ?? "") }
        .accessibilityAction(.magicTap) { if player.current != nil { player.toggle() } }
        .tint(Color("Accent"))
        .onChange(of: requests.target, initial: true, openRequest)
        .onChange(of: AppSession.current?.requestedSection, initial: true, openSection)
        .alert("Sistemska obvestila", isPresented: $offersNotifications) {
            Button("Vklopi obvestila") {
                offeredNotifications = true
                Task {
                    do { try await podcasts.setNotificationsEnabled(true) }
                    catch { library.message = error.localizedDescription }
                }
            }
            Button("Pozneje", role: .cancel) { offeredNotifications = true }
        } message: {
            Text("Za obvestila o novih epizodah podkastov, na katere si naročen, dovoli obvestila. To lahko spremeniš v nastavitvah.")
        }
        .task(preparePodcasts)
        .task(id: scenePhase) {
            guard scenePhase == .active, !offeredNotifications else { return }
            await podcasts.load()
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            guard !Task.isCancelled, !offeredNotifications, !offersNotifications else { return }
            guard status == .notDetermined, !podcasts.library.notificationsEnabled else {
                offeredNotifications = true
                return
            }
            guard notice == nil, !presentingPlayer, !flow.link, !flow.picking, library.message == nil else { return }
            offersNotifications = true
        }
        .onChange(of: podcasts.library.pendingDownloads, runDownloads)
        .onChange(of: podcasts.isLoaded, initial: true, runDownloads)
        .onChange(of: player.current?.id) { _, id in
            if let id {
                podcasts.clearNew(id)
                NoticeCenter.shared.markRead(episodeID: id)
            }
            runDownloads()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { NoticeCenter.shared.reload() }
            if phase == .background { runDownloads() }
        }
    }

    /// Reads the subscriptions from the device. The network is used only when the user asked for it.
    private func preparePodcasts() async {
        await podcasts.load()
        if podcasts.library.refreshesOnLaunch == true { await podcasts.refreshIfStale() }
    }

    private func runDownloads() {
        AutomaticDownloads.shared.run(positions: library.positions, current: player.current?.id)
    }

    // MARK: Opening from outside

    private func playerClosed() {
        if requests.target != nil { openRequest() } else if player.current != nil { titleFocus = true }
    }

    /// Opens what a system notification names. An open sheet closes first and then calls this again.
    private func openRequest() {
        guard let target = requests.target else { return }
        if presentingPlayer || importer.link {
            presentingPlayer = false
            importer.link = false
            return
        }
        requests.target = nil
        if target == .downloads { tab = .downloads } else { notice = target }
    }

    private func openSection() {
        guard let session = AppSession.current, let section = session.requestedSection else { return }
        session.requestedSection = nil
        presentingPlayer = false
        notice = nil
        switch section {
        case .listen: tab = .listen
        case .library:
            libraryPath = []
            tab = .library
        case .downloads: tab = .downloads
        case .search: tab = .search
        default:
            if let destination = section.destination { libraryPath = [destination] }
            tab = .library
        }
    }
}
