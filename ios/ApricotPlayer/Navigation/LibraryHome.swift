import SwiftUI

/// The second tab: everything the app has, by kind.
struct LibraryHome: View {
    @Environment(Library.self) private var library
    @Binding var path: [Destination]
    @AccessibilityFocusState(for: .voiceOver) private var focus: Destination?
    @State private var pending: ReturnTarget<Destination>?
    @State private var visible = Set<Destination>()
    @State private var restore: Destination?
    @AppStorage("pinned") private var pinned = Destination.defaultShortcuts

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { reader in
                List {
                    Section("Shranjeno") {
                        entries([.files, .favorites, .later, .bookmarks, .playlists, .smart, .unfinished, .history])
                    }
                    Section("Viri") { entries([.podcasts, .radio, .television, .audioVault, .youtube, .spotify, .soundCloud]) }
                    Section { entries([.notices, .queue, .tools, .sync, .remote]) }
                }
                .navigationTitle("Knjižnica")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Nastavitve", systemImage: "gearshape") { open(.settings) }
                            .accessibilityFocused($focus, equals: .settings)
                            .accessibilityIdentifier("open.settings")
                    }
                }
                .navigationDestination(for: Destination.self) { destination in destination.screen }
                .onChange(of: path) { old, new in
                    guard new.isEmpty, !old.isEmpty, let target = pending else { return }
                    pending = nil
                    guard let id = target.resolve(in: Destination.allCases), focus != id else { return }
                    restore = id
                    if id == .settings || visible.contains(id) {
                        focus = id
                        restore = nil
                    } else { reader.scrollTo(id, anchor: .center) }
                }
                .onChange(of: focus) { _, value in
                    if let value, value != restore { restore = nil }
                }
            }
        }
    }

    private func entries(_ items: [Destination]) -> some View {
        ForEach(items) { destination in
            let isPinned = Destination.shortcuts(in: pinned).contains(destination)
            let action: LocalizedStringResource = isPinned ? "Odpni z začetnega zaslona" : "Pripni na začetni zaslon"
            entry(destination)
                .accessibilityAction(named: action) { toggle(destination) }
                .contextMenu { Button(action, systemImage: "pin") { toggle(destination) } }
        }
    }

    private func entry(_ destination: Destination) -> some View {
        OpenRow(title: String(localized: destination.name), symbol: destination.symbol) { open(destination) }
            .frame(minHeight: 44)
            .id(destination)
            .accessibilityIdentifier("open." + destination.id)
            .accessibilityFocused($focus, equals: destination)
            .onAppear {
                visible.insert(destination)
                if path.isEmpty, restore == destination {
                    focus = destination
                    restore = nil
                }
            }
            .onDisappear { visible.remove(destination) }
    }

    private func open(_ destination: Destination) {
        pending = ReturnTarget(source: destination, order: Destination.allCases)
        path.append(destination)
    }

    private func toggle(_ destination: Destination) {
        pinned = Destination.toggling(destination, in: pinned)
        library.announce(Destination.shortcuts(in: pinned).contains(destination)
            ? String(localized: "Bližnjica dodana") : String(localized: "Bližnjica odstranjena"))
    }
}
