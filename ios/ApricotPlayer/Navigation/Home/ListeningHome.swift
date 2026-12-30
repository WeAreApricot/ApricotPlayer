import SwiftUI

/// The first tab. Double-tapping a recording plays it; everything else opens a screen and returns to its row.
struct ListeningHome: View {
    @Environment(Library.self) private var library
    @Environment(ImportFlow.self) private var importer
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @AppStorage("pinned") private var pinned = Destination.defaultShortcuts
    @AppStorage(HomeSection.orderKey) private var order = ""
    @State private var editingHome = false
    @State private var content = HomeContent()
    @State private var held: HomeSection?
    @State private var showsSettings = false
    @AccessibilityFocusState(for: .voiceOver) private var buttonFocus: HomeButton?
    private let podcasts = PodcastStore.shared
    private let notices = NoticeCenter.shared

    @State private var importOrigin: HomeButton?
    private enum HomeButton { case open, edit, settings, file, link }

    private var shortcuts: [Destination] { Destination.shortcuts(in: pinned) }

    var body: some View {
        NavigationStack {
            ReturningList(rowIDs: rowIDs) { (navigator: ListNavigator<HomeRoute>) in
                if content.isEmpty { openSection }
                ForEach(HomeSection.ordered(order), id: \.self) { item in
                    switch item {
                    case .notices:
                        Section {
                            let unread = notices.unreadCount
                            OpenRow(title: String(localized: Destination.notices.name), symbol: unread > 0 ? "bell.badge" : "bell",
                                    detail: NoticeText.unread(unread)) {
                                navigator.open(.screen(.notices), from: "notices")
                            }
                            .frame(minHeight: 44)
                            .accessibilityLabel(Text(Destination.notices.name))
                            .accessibilityValue(NoticeText.unread(unread))
                            .accessibilityFocused(navigator.focus, equals: "notices")
                            .accessibilityIdentifier("open.notices")
                            .id("notices")
                        }
                    case .shortcuts:
                        if !shortcuts.isEmpty {
                            Section("Bližnjice") { ForEach(shortcuts) { shortcut($0, navigator) } }
                        }
                    default: section(of: item, navigator)
                    }
                }
            } screen: { route in
                switch route {
                case .screen(let destination): destination.screen
                case .episode(let id): NoticeTargetView(target: .episode(id))
                }
            }
            .navigationTitle("Poslušaj")
            .navigationDestination(isPresented: $showsSettings) { SettingsView() }
            .navigationDestination(isPresented: $editingHome) { HomeShortcutsView() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Uredi začetni zaslon", systemImage: "list.bullet.indent") { editingHome = true }
                        .accessibilityFocused($buttonFocus, equals: .edit)
                        .accessibilityIdentifier("home.edit")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu("Odpri", systemImage: "plus") {
                        Button("Odpri datoteko", systemImage: "doc.badge.plus") { openFile(from: .open) }
                            .accessibilityIdentifier("menu.file")
                        Button("Odpri povezavo", systemImage: "link") { openLink(from: .open) }
                            .accessibilityIdentifier("menu.link")
                    }
                        .accessibilityFocused($buttonFocus, equals: .open)
                        .accessibilityIdentifier("open.menu")
                    Button("Nastavitve", systemImage: "gearshape") { showsSettings = true }
                        .accessibilityFocused($buttonFocus, equals: .settings)
                        .accessibilityIdentifier("open.settings")
                }
            }
        }
        .onChange(of: editingHome) { _, isOpen in if !isOpen { buttonFocus = .edit } }
        .onChange(of: showsSettings) { _, isOpen in if !isOpen { buttonFocus = .settings } }
        .onChange(of: importer.picking) { _, isOpen in if !isOpen { returnFromImport() } }
        .onChange(of: importer.link) { _, isOpen in if !isOpen { returnFromImport() } }
        // Runs only while the home is on the screen, so an opened screen always returns to the same rows.
        .task(follow)
        .onChange(of: held) { _, section in update(holding: section) }
    }

    private func section(of section: HomeSection, _ navigator: ListNavigator<HomeRoute>) -> some View {
        HomeTrackSection(section: section, content: content, podcasts: podcasts, navigator: navigator) { isFocused in
            if isFocused { held = section } else if held == section { held = nil }
        }
    }

    /// With nothing to continue, opening something is the first thing to offer.
    private var openSection: some View {
        Section {
            Button("Odpri datoteko", systemImage: "doc.badge.plus") { openFile(from: .file) }
                .accessibilityFocused($buttonFocus, equals: .file)
                .accessibilityIdentifier("open.file")
            Button("Odpri povezavo", systemImage: "link") { openLink(from: .link) }
                .accessibilityFocused($buttonFocus, equals: .link)
                .accessibilityIdentifier("open.link")
        }
    }

    private func openFile(from origin: HomeButton) {
        guard !importer.busy else { return }
        importOrigin = origin
        importer.open(.media, play: true)
    }

    private func openLink(from origin: HomeButton) {
        importOrigin = origin
        importer.link = true
    }

    private func returnFromImport() {
        guard let origin = importOrigin else { return }
        importOrigin = nil
        buttonFocus = content.isEmpty ? origin : .open
    }

    private func shortcut(_ destination: Destination, _ navigator: ListNavigator<HomeRoute>) -> some View {
        let id = "shortcut:" + destination.id
        return OpenRow(title: String(localized: destination.name), symbol: destination.symbol) {
            navigator.open(.screen(destination), from: id)
        }
        .frame(minHeight: 44)
        .swipeActions {
            Button("Odstrani bližnjico", systemImage: "pin.slash") {
                navigator.willRemove(id)
                pinned = Destination.toggling(destination, in: pinned)
                library.announce(String(localized: "Bližnjica odstranjena"))
            }
        }
        .accessibilityFocused(navigator.focus, equals: id)
        .accessibilityIdentifier("open." + destination.id)
        .id(id)
    }

    private var rowIDs: [String] {
        func ids(_ section: HomeSection) -> [String] {
            (content.rows[section] ?? []).map(section.rowID) + (content.showsWhole(section) ? [section.wholeID] : [])
        }
        return HomeSection.ordered(order).flatMap { item -> [String] in
            switch item {
            case .notices: ["notices"]
            case .shortcuts: shortcuts.map { "shortcut:" + $0.id }
            default: ids(item)
            }
        }
    }

    private func follow() async {
        // After a screen closes, VoiceOver needs a moment to report the row it returned to.
        if isVoiceOverRunning, !content.isEmpty { try? await Task.sleep(for: .milliseconds(1500)) }
        guard !Task.isCancelled else { return }
        for await lists in Observations({ HomeLists(library: library, podcasts: podcasts) }) {
            content.update(to: lists, holding: held)
        }
    }

    private func update(holding section: HomeSection?) {
        content.update(to: HomeLists(library: library, podcasts: podcasts), holding: section)
    }
}
