import SwiftUI

/// Settings by what the listener wants to change. Single choices are here; the rest is one level deeper.
struct SettingsView: View {
    @Environment(Library.self) private var library
    @AppStorage(Announcer.shortKey) private var usesShortAnnouncements = false
    @State private var isClearing = false

    private static let groups: [(title: LocalizedStringResource, pages: [SettingsPage])] = [
        ("Predvajanje", [.playback, .sound, .music]),
        ("Podkasti in prenosi", [.podcasts, .notices]),
        ("Začetni zaslon in iPhone", [.shortcuts, .siri]),
    ]

    var body: some View {
        ReturningList(rowIDs: rowIDs) { (navigator: ListNavigator<SettingsPage>) in
            ForEach(Self.groups, id: \.pages) { group in
                Section { rows(group.pages, navigator) } header: { Text(group.title) }
            }
            announcements
            privacy
            Section("Podatki") { rows([.sync, .backup, .storage, .erase], navigator) }
            about(navigator)
        } screen: { page in
            page.screen
        }
        .navigationTitle("Nastavitve")
    }

    private var rowIDs: [String] {
        (Self.groups.flatMap(\.pages) + [.sync, .backup, .storage, .erase, .diagnostics, .licenses]).map(\.rawValue)
    }

    private func rows(_ pages: [SettingsPage], _ navigator: ListNavigator<SettingsPage>) -> some View {
        ForEach(pages, id: \.self) { page in
            OpenRow(title: String(localized: page.title), symbol: page.symbol) {
                // This one also opens from Obvestila and brings its own bar.
                if page == .notices { navigator.present(page, from: page.rawValue) } else { navigator.open(page, from: page.rawValue) }
            }
            .frame(minHeight: 44)
            .accessibilityFocused(navigator.focus, equals: page.rawValue)
            .accessibilityIdentifier("settings." + page.rawValue)
            .id(page.rawValue)
        }
    }

    private var announcements: some View {
        Section {
            Picker("Obvestila VoiceOverja", selection: $usesShortAnnouncements) {
                Text("Polna").tag(false)
                Text("Kratka").tag(true)
            }
        } header: {
            Text("Dostopnost")
        } footer: {
            Text("Kratka obvestila povedo samo rezultat, na primer Dodano namesto Dodano v vrsto. Napake so vedno cele.")
        }
    }

    private var privacy: some View {
        @Bindable var library = library
        return Section {
            Toggle("Shranjuj zgodovino poslušanja", isOn: $library.keepsHistory)
            Button("Počisti zgodovino", role: .destructive) { isClearing = true }
                .confirmationDialog("Počistim zgodovino?", isPresented: $isClearing, titleVisibility: .visible) {
                    Button("Počisti", role: .destructive, action: clearHistory)
                } message: {
                    Text("Izbrišejo se zgodovina, števci poslušanj ter nazadnje predvajane postaje in kanali. Shranjeni položaji ostanejo.")
                }
        } header: {
            Text("Zasebnost")
        } footer: {
            Text("Zgodovina ostane na iPhonu, razen če jo izbereš za sinhronizacijo.")
        }
    }

    private func about(_ navigator: ListNavigator<SettingsPage>) -> some View {
        Section("O aplikaciji") {
            LabeledContent("ApricotPlayer", value: AppVersion.current)
            rows([.diagnostics, .licenses], navigator)
            if let website = URL(string: "https://weareapricot.github.io/ApricotPlayer/") { Link("Spletna stran projekta", destination: website) }
            if let policy = URL(string: "https://weareapricot.github.io/ApricotPlayer/privacy.html") { Link("Pravilnik o zasebnosti", destination: policy) }
        }
    }

    private func clearHistory() {
        library.clearHistory()
        RecentChannels.shared.clear()
        do {
            try RadioStore.shared.clearRecent()
            Announcer.post(String(localized: "Zgodovina je počiščena"), short: String(localized: "Počiščeno"), isUrgent: true)
        } catch {
            library.message = error.localizedDescription
        }
    }
}
