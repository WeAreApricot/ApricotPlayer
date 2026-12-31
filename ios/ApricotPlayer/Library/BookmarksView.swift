import SwiftUI

struct BookmarksView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @State private var editing: Bookmark?
    @State private var name = ""
    @State private var query = ""
    @AccessibilityFocusState private var focused: UUID?

    var body: some View {
        let marks = library.bookmarks.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.track.matches(query) }
        List {
            if player.canSeek {
                Button("Dodaj trenutni položaj", systemImage: "bookmark.fill") { player.addBookmark() }
            }
            if marks.isEmpty { ContentUnavailableView("Ni zaznamkov", systemImage: "bookmark") }
            ForEach(marks) { mark in
                Button {
                    player.play(mark.track, at: mark.seconds)
                } label: {
                    VStack(alignment: .leading) {
                        Text(mark.name)
                        if mark.name != mark.track.title { Text(mark.track.title).foregroundStyle(.secondary) }
                        Text(PlaybackTime.clock(mark.seconds))
                            .accessibilityLabel(PlaybackTime.spoken(mark.seconds))
                            .font(.subheadline)
                    }
                }
                .accessibilityFocused($focused, equals: mark.id)
                .contextMenu { actions(mark, marks: marks) }
                .accessibilityActions { actions(mark, marks: marks) }
                .swipeActions { actions(mark, marks: marks) }
            }
        }
        .navigationTitle("Zaznamki")
        .searchable(text: $query)
        .alert("Preimenuj zaznamek", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { mark in
            TextField("Ime", text: $name)
            Button("Shrani") {
                if let index = library.bookmarks.firstIndex(where: { $0.id == mark.id }) { library.bookmarks[index].name = name }
                focused = mark.id
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Prekliči", role: .cancel) { focused = mark.id }
        }
    }

    @ViewBuilder private func actions(_ mark: Bookmark, marks: [Bookmark]) -> some View {
        Button("Preimenuj", systemImage: "pencil") { name = mark.name; editing = mark }
        Button("Izbriši zaznamek", systemImage: "trash", role: .destructive) {
            let target = ReturnTarget(source: mark.id, order: marks.map(\.id))
            library.bookmarks.removeAll { $0.id == mark.id }
            focused = target.resolve(in: marks.map(\.id).filter { $0 != mark.id })
        }
    }
}
