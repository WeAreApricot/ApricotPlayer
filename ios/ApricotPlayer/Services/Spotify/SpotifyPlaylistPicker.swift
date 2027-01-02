import SwiftUI

/// Chooses a Spotify playlist the user may change.
struct SpotifyPlaylistPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var list = Self.playlists()
    @State private var message: String?
    @State private var isAdding = false
    let item: SpotifyItem

    var body: some View {
        NavigationStack {
            ReturningList(rowIDs: list.rows.map(\.id)) { (navigator: ListNavigator<String>) in
                PagedRows(list: list, navigator: navigator, emptyText: "Ni seznamov") { row in
                    Button(row.item.title) { add(to: row.item) }.disabled(isAdding)
                }
            } screen: { _ in
                EmptyView()
            }
            .navigationTitle("Dodaj na seznam")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } } }
            .task { await list.start() }
            .errorAlert($message)
        }
    }

    /// Only the lists the user may change.
    private static func playlists() -> PagedList<SpotifyItem> {
        PagedList { next in
            guard let api = SpotifyAPI.shared else { throw ServiceError.signIn }
            let own = try await api.userID()
            var page = PagedList<SpotifyItem>.Page(items: [], next: next)
            // A whole page can hold only the lists of others.
            repeat {
                page = try await api.page(.library(.playlist), after: page.next)
                page.items = page.items.filter { $0.ownerID == own || $0.isCollaborative }
            } while page.items.isEmpty && page.next != nil
            return page
        }
    }

    private func add(to playlist: SpotifyItem) {
        // A second choice would add it to both lists.
        guard !isAdding else { return }
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                try await SpotifyAPI.shared?.add(item, to: playlist)
                dismiss()
                Announcer.post(String(localized: "Dodano na seznam \(playlist.title)"), short: String(localized: "Dodano"), isUrgent: true)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
