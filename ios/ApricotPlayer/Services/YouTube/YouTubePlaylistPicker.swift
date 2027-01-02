import SwiftUI

/// Chooses one of the user's playlists for a video.
struct YouTubePlaylistPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var list = Self.playlists()
    @State private var message: String?
    @State private var isAdding = false
    let video: YouTubeItem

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

    private static func playlists() -> PagedList<YouTubeItem> {
        PagedList { next in
            guard let api = YouTubeAPI.shared else { throw ServiceError.signIn }
            return try await api.page(.playlists, after: next)
        }
    }

    private func add(to playlist: YouTubeItem) {
        // A second choice would add it to both lists.
        guard !isAdding else { return }
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                try await YouTubeAPI.shared?.add(video, to: playlist)
                dismiss()
                Announcer.post(String(localized: "Dodano na seznam \(playlist.title)"), short: String(localized: "Dodano"), isUrgent: true)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
