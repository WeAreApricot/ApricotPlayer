import SwiftUI

struct LibraryHome: View {
    private enum Input { case file, link }
    @AccessibilityFocusState(for: .voiceOver) private var inputFocus: Input?
    @State private var path: [Destination] = []
    @AccessibilityFocusState(for: .voiceOver) private var focus: Destination?
    @State private var pending: ReturnTarget<Destination>?
    @State private var visible = Set<Destination>()
    @State private var restore: Destination?
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ImportFlow.self) private var importer
    @AppStorage("pinned") private var pinned = "files,podcasts,radio,later"
    @State private var visibleHistory: [Track.ID]?
    @State private var focusedRecent: String?
    let home: Bool
    private var shortcuts: [Destination] {
        pinned.split(separator: ",").compactMap { Destination(rawValue: String($0)) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { reader in
                List {
                    if home { listening } else { catalog }
                }
                .onDisappear {
                    focusedRecent = nil
                    visibleHistory = nil
                }
                .onChange(of: library.history.isEmpty) { _, empty in
                    if empty { visibleHistory = nil }
                }
                .navigationTitle(home ? "Poslušaj" : "Knjižnica")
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
                    let id = target.resolve(in: home ? shortcuts + [.settings] : Destination.allCases)
                    guard let id, focus != id else { return }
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

    @ViewBuilder private var listening: some View {
        // Keep the activated recent row mounted while VoiceOver is reading it.
        let last = library.last
        if let track = last {
            Section("Nadaljuj") { TrackRow(track: track) }
        }
        Section {
            Button("Odpri datoteko", systemImage: "doc.badge.plus") { importer.open(.media, play: true) }
                .accessibilityFocused($inputFocus, equals: .file)
                .accessibilityIdentifier("open.file")
                .onChange(of: importer.picking) { _, open in
                    if !open && importer.playAfterImport { inputFocus = .file }
                }
            Button("Odpri povezavo", systemImage: "link") { importer.link = true }
                .accessibilityFocused($inputFocus, equals: .link)
                .accessibilityIdentifier("open.link")
                .onChange(of: importer.link) { _, open in if !open { inputFocus = .link } }
        }
        Section("Bližnjice") {
            ForEach(shortcuts) { destination in
                entry(destination)
                    .accessibilityAction(named: "Odstrani bližnjico") { toggle(destination) }
                    .swipeActions { Button("Odstrani", systemImage: "pin.slash") { toggle(destination) } }
            }
        }
        // Only the order stays fixed under VoiceOver. Titles always come from the library.
        let recent = visibleHistory.map { order in
            order.compactMap { id in library.history.first { $0.id == id } }
        } ?? Array(library.history.filter { $0.id != last?.id }.prefix(5))
        if !recent.isEmpty {
            Section("Pred kratkim") {
                ForEach(recent) { track in
                    TrackRow(track: track, voiceOverFocusChanged: { focused in
                        if focused {
                            focusedRecent = track.id
                            visibleHistory = recent.map(\.id)
                        } else if focusedRecent == track.id {
                            focusedRecent = nil
                            visibleHistory = nil
                        }
                    })
                }
            }
        }
    }

    @ViewBuilder private var catalog: some View {
        Section("Shranjeno") {
            entries([.files, .favorites, .later, .bookmarks, .playlists, .smart, .unfinished, .history])
        }
        Section("Viri") { entries([.podcasts, .radio, .television, .audioVault]) }
        Section { entries([.queue, .tools, .sync]) }
    }

    private func entries(_ items: [Destination]) -> some View {
        ForEach(items) { destination in
            let action: LocalizedStringResource = shortcuts.contains(destination) ? "Odpni z začetnega zaslona" : "Pripni na začetni zaslon"
            entry(destination)
                .accessibilityAction(named: action) { toggle(destination) }
                .contextMenu { Button(action, systemImage: "pin") { toggle(destination) } }
        }
    }

    private func entry(_ destination: Destination) -> some View {
        Button { open(destination) } label: {
            HStack {
                Label(destination.name, systemImage: destination.symbol)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        pending = ReturnTarget(source: destination, order: home ? shortcuts : Destination.allCases)
        path.append(destination)
    }

    private func toggle(_ destination: Destination) {
        var list = shortcuts
        if list.contains(destination) { list.removeAll { $0 == destination } }
        else { list.append(destination) }
        let target = ReturnTarget(source: destination, order: shortcuts)
        pinned = list.map(\.rawValue).joined(separator: ",")
        if home { focus = target.resolve(in: list) ?? .settings }
        library.announce(list.contains(destination) ? "Bližnjica dodana" : "Bližnjica odstranjena")
    }
}
