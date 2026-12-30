import SwiftUI

/// One level of a folder that is played in place.
struct FolderView: View {
    private static let lastRow = "last"
    private static let lastFolderRow = "last-folder"

    let location: FolderLocation
    @State private var store = FolderStore.shared
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var entries: [FolderEntry]?
    @State private var found: [FolderEntry]?
    /// Read once per visit, so playing a row does not move the list.
    @State private var last: Track?
    @State private var query = ""
    @State private var errorText: String?
    @State private var isPicking = false
    @State private var isBusy = false

    private var shown: [FolderEntry] { query.isEmpty ? entries ?? [] : found ?? [] }

    var body: some View {
        let shown = shown
        ReturningList(rowIDs: [Self.lastRow, Self.lastFolderRow] + shown.map(\.id)) { navigator in
            if let errorText { FolderErrorSection(text: errorText, retry: reload, choose: { isPicking = true }) }
            if query.isEmpty {
                if let last { lastSection(last, navigator) }
                if let entries, !entries.isEmpty { playSection(entries) }
            }
            if entries == nil || (!query.isEmpty && found == nil) {
                if errorText == nil { ProgressView(query.isEmpty ? "Berem mapo" : "Iščem po mapi in podmapah") }
            } else if shown.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("V mapi ni podprtih posnetkov", systemImage: "folder")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                rows(shown, navigator)
            }
        } screen: { (entry: FolderEntry) in
            FolderEntryView(entry: entry)
        }
        .navigationTitle(location.path.isEmpty ? store.source(location.source)?.name ?? "" : location.name)
        .searchable(text: $query, prompt: "Išči v mapi in podmapah")
        .toolbar {
            Button("Osveži mapo", systemImage: "arrow.clockwise", action: reload)
        }
        .refreshable { await load() }
        .task {
            // Coming back from a subfolder keeps the list as it was.
            guard entries == nil else { return }
            if location.path.isEmpty { last = store.source(location.source)?.last }
            await load()
        }
        .task(id: query) { await search() }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder], onCompletion: chosen)
    }

    // MARK: Rows

    private func lastSection(_ last: Track, _ navigator: ListNavigator<FolderEntry>) -> some View {
        Section("Nadaljuj") {
            TrackRow(track: last)
                .accessibilityFocused(navigator.focus, equals: Self.lastRow)
                .id(Self.lastRow)
            if let folder = FolderLocation(last.url)?.parent, folder != location {
                OpenRow(title: String(localized: "Odpri mapo \(folder.name)"), symbol: "folder") {
                    navigator.open(FolderEntry(location: folder, kind: .folder), from: Self.lastFolderRow)
                }
                .accessibilityFocused(navigator.focus, equals: Self.lastFolderRow)
                .id(Self.lastFolderRow)
            }
        }
    }

    private func playSection(_ entries: [FolderEntry]) -> some View {
        Section {
            if entries.contains(where: { $0.kind != .folder }) {
                Button("Predvajaj vse", systemImage: "play.fill") { play(subfolders: false) }
                Button("Premešaj", systemImage: "shuffle") { play(subfolders: false, shuffled: true) }
            }
            if entries.contains(where: { $0.kind == .folder }) {
                Button("Predvajaj skupaj s podmapami", systemImage: "play.square.stack") { play(subfolders: true) }
            }
        }
        .disabled(isBusy)
    }

    private func rows(_ shown: [FolderEntry], _ navigator: ListNavigator<FolderEntry>) -> some View {
        let media = shown.filter { $0.kind == .media }
        let tracks = media.map(\.location.track)
        let positions = Dictionary(uniqueKeysWithValues: media.enumerated().map { ($1.id, $0) })
        return Section(query.isEmpty ? "Vsebina" : "Zadetki") {
            ForEach(shown) { entry in
                Group {
                    if let index = positions[entry.id] {
                        TrackRow(track: tracks[index], context: tracks, index: index, note: note(entry))
                    } else {
                        OpenRow(
                            title: entry.kind == .sheet ? (entry.location.name as NSString).deletingPathExtension : entry.location.name,
                            symbol: entry.kind == .sheet ? "list.number" : "folder", detail: detail(entry)
                        ) { navigator.open(entry, from: entry.id) }
                        .frame(minHeight: 44)
                    }
                }
                .accessibilityFocused(navigator.focus, equals: entry.id)
                .id(entry.id)
            }
        }
    }

    /// The folder is already in the title. Only a search result has to say where it is.
    private func note(_ entry: FolderEntry) -> String {
        if entry.isRemote { return String(localized: "Ni še preneseno na iPhone") }
        return query.isEmpty ? "" : entry.location.parent.path
    }

    private func detail(_ entry: FolderEntry) -> String {
        let kind = entry.kind == .sheet ? String(localized: "Album s seznamom skladb") : String(localized: "Mapa")
        let place = note(entry)
        return place.isEmpty ? kind : "\(kind) · \(place)"
    }

    // MARK: Reading

    private func reload() {
        Task {
            await load()
            if errorText == nil { library.announce(String(localized: "Mapa je osvežena")) }
        }
    }

    private func load() async {
        do {
            let root = try await store.root(of: location.source)
            entries = try await FolderReader.contents(of: location, in: root)
            errorText = nil
        } catch {
            guard !Task.isCancelled else { return }
            show(error)
        }
    }

    private func search() async {
        found = nil
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(400))
            let root = try await store.root(of: location.source)
            let result = try await FolderReader.search(text, below: location, in: root)
            try Task.checkCancellation()
            found = result
            library.announce(String(localized: "Število zadetkov: \(result.count)"))
        } catch {
            guard !Task.isCancelled else { return }
            found = []
            show(error)
        }
    }

    private func play(subfolders: Bool, shuffled: Bool = false) {
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let root = try await store.root(of: location.source)
                let tracks = try await FolderReader.recordings(in: location, withSubfolders: subfolders, root: root)
                guard !tracks.isEmpty else {
                    library.announce(String(localized: "V mapi ni podprtih posnetkov"))
                    return
                }
                player.playAll(shuffled ? tracks.shuffled() : tracks)
            } catch { show(error) }
        }
    }

    private func show(_ error: any Error) {
        errorText = error.localizedDescription
        library.announce(error.localizedDescription)
    }

    private func chosen(_ result: Result<URL, any Error>) {
        Task {
            do {
                try await store.choose(result.get(), for: location.source)
                await load()
                if errorText == nil { library.announce(String(localized: "Mapa je spet dostopna")) }
            } catch { show(error) }
        }
    }
}
