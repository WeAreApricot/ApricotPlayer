import SwiftUI

/// Title, tags and technical details of one file.
struct LocalFileView: View {
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @State private var name: String
    @State private var artist: String
    @State private var album: String
    @State private var writesTags = false
    @State private var info: FileInfo?
    @State private var errorText: String?
    @State private var isSaving = false
    @AccessibilityFocusState private var isErrorFocused: Bool

    init(track: Track) {
        self.track = track
        _name = State(initialValue: track.title)
        _artist = State(initialValue: track.tags?.artist ?? "")
        _album = State(initialValue: track.tags?.album ?? "")
    }

    private var title: String { Self.clean(name) }
    private var isImported: Bool { Library.isImported(track) }
    private var hasChanges: Bool {
        title != track.title || Self.clean(artist) != track.tags?.artist ?? "" || Self.clean(album) != track.tags?.album ?? ""
    }
    /// One file with several tracks has only one set of tags.
    private var canWriteTags: Bool { isImported && track.segment == nil && TagWriter.supports(track.url) }

    var body: some View {
        NavigationStack {
            Form {
                if let errorText {
                    Text(errorText).accessibilityFocused($isErrorFocused)
                }
                if let cover = track.cover {
                    AsyncImage(url: cover) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                        .frame(maxWidth: .infinity, maxHeight: 200)
                        .accessibilityElement()
                        .accessibilityLabel("Naslovnica")
                }
                if FolderLocation(track.url) == nil { editing } else { LabeledContent("Naslov", value: track.title) }
                details
                sharing
            }
            .navigationTitle("Podatki o datoteki")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zapri") { dismiss() }.disabled(isSaving) }
                if FolderLocation(track.url) == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Shrani", action: save).disabled(title.isEmpty || !hasChanges || isSaving)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
            .task { await loadInfo() }
        }
    }

    private var editing: some View {
        Section {
            TextField("Naslov", text: $name)
            TextField("Izvajalec", text: $artist)
            TextField("Album", text: $album)
            if canWriteTags {
                Toggle("Zapiši tudi v datoteko", isOn: $writesTags)
                    .disabled(player.current?.id == track.id)
            }
        } header: {
            Text("Podatki v knjižnici")
        } footer: {
            if !canWriteTags {
                Text("Spremeni se zapis v knjižnici. Oznake v sami datoteki ostanejo enake, ker jih iOS pri tej obliki ne zna varno zapisati.")
            } else if player.current?.id == track.id {
                Text("Spremeni se zapis v knjižnici. Oznake v datoteko lahko zapišeš, ko posnetek ni v predvajalniku.")
            } else {
                Text("Spremeni se zapis v knjižnici. Pred zapisom v datoteko se naredi in preveri nova kopija.")
            }
        }
    }

    @ViewBuilder private var details: some View {
        Section("Datoteka") {
            if let info {
                LabeledContent("Ime datoteke", value: info.name)
                LabeledContent("Vrsta", value: info.codec.map { "\(info.kind), \($0)" } ?? info.kind)
                LabeledContent("Velikost", value: Int64(info.byteCount), format: .byteCount(style: .file))
                if let duration = track.segment == nil ? info.duration : track.duration {
                    LabeledContent("Trajanje") {
                        Text(PlaybackTime.clock(duration)).accessibilityLabel(PlaybackTime.spoken(duration))
                    }
                }
                if let rate = info.bitRate {
                    LabeledContent("Bitna hitrost", value: String(localized: "\(Int((rate / 1_000).rounded())) kb/s"))
                }
                if let rate = info.sampleRate {
                    LabeledContent("Frekvenca vzorčenja", value: String(localized: "\((rate / 1_000).formatted(.number.precision(.fractionLength(0...2)))) kHz"))
                }
                if let channels = info.channels { LabeledContent("Število kanalov", value: channels, format: .number) }
                if info.chapterCount > 0 { LabeledContent("Število poglavij", value: info.chapterCount, format: .number) }
            } else if errorText == nil {
                ProgressView("Berem datoteko")
            }
            if let genre = track.tags?.genre { LabeledContent("Zvrst", value: genre) }
            if let number = track.tags?.number { LabeledContent("Številka skladbe", value: number, format: .number) }
            if let folder = track.folder { LabeledContent("Mapa v knjižnici", value: folder) }
        }
    }

    @ViewBuilder private var sharing: some View {
        if let file = Library.sharedFiles([track]).first {
            Section {
                ShareLink(item: file, preview: SharePreview(file.name)) {
                    Label("Deli datoteko", systemImage: "square.and.arrow.up")
                }
            }
        } else if FolderLocation(track.url) != nil {
            Section {
                Text("Datoteka je v izbrani mapi in je ApricotPlayer ne spreminja. Deliš ali preimenuješ jo v aplikaciji Datoteke.")
            }
        }
    }

    private static func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func loadInfo() async {
        do {
            info = try await FileInfo.read(LocalAudio.open(track, library: library))
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            let (artist, album) = (Self.clean(artist), Self.clean(album))
            if writesTags, canWriteTags, player.current?.id != track.id {
                do {
                    try await TagWriter.write(title: title, artist: artist, album: album, to: Library.remap(track.url))
                } catch {
                    errorText = error.localizedDescription
                    isErrorFocused = true
                    return
                }
            }
            library.updateFile(track.id) { copy in
                copy.title = title
                if copy.subtitle == copy.tags?.artist ?? "" { copy.subtitle = artist }
                copy.tags = copy.tags ?? MediaTags()
                copy.tags?.artist = artist.isEmpty ? nil : artist
                copy.tags?.album = album.isEmpty ? nil : album
            }
            library.flush()
            player.queue.renameLocal(track, title: title)
            if player.current?.id == track.id { player.updateNowPlaying() }
            dismiss()
        }
    }
}

extension Library {
    /// Lists that keep their own copies, such as smart lists, may still hold a title from before a rename.
    func latest(_ items: [Track]) -> [Track] {
        guard items.contains(where: { $0.kind == .file }) else { return items }
        let known = Dictionary(tracks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return items.map { item in
            guard item.kind == .file, let title = known[item.id] else { return item }
            var copy = item
            copy.title = title
            return copy
        }
    }

    func renameLocal(_ track: Track, title: String) {
        guard track.kind == .file, !title.isEmpty else { return }
        updateFile(track.id) { $0.title = title }
        flush()
    }
}
