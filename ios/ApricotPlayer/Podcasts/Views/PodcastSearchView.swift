import SwiftUI

/// Podcast directory search. The app's universal search pushes it with the typed query.
struct PodcastSearchView: View {
    private let store: PodcastStore
    @State private var text: String
    @State private var submitted: String

    init(query: String) {
        self.init(query: query, store: .shared)
    }

    init(query: String, store: PodcastStore) {
        self.store = store
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        _text = State(initialValue: query)
        _submitted = State(initialValue: query)
    }

    var body: some View {
        PodcastDirectoryResults(request: submitted.isEmpty ? nil : .search(submitted), store: store)
            .navigationTitle("Iskanje podkastov")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Ime, avtor ali tema")
            .onSubmit(of: .search, submit)
            .onChange(of: text) { if text.isEmpty { submitted = "" } }
    }

    private func submit() {
        submitted = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
