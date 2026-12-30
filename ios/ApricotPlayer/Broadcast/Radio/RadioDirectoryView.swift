import SwiftUI

/// Countries, regions, languages, tags or codecs. For Surprise me a row plays
/// a random station at once.
struct RadioDirectoryView: View {
    let directory: RadioDirectory
    let isSurprise: Bool
    @State private var model: RadioDirectoryModel
    @State private var text = ""

    init(directory: RadioDirectory, isSurprise: Bool) {
        self.directory = directory
        self.isSurprise = isSurprise
        _model = State(initialValue: RadioDirectoryModel(directory: directory, client: RadioStore.shared.client))
    }

    var body: some View {
        ReturningList(rowIDs: model.entries.map(\.id)) { navigator in
            ForEach(model.entries) { entry in
                RadioDirectoryRow(entry: entry, directory: directory, isSurprise: isSurprise) {
                    navigator.open(.stations(.category(entry.category(in: directory))), from: entry.id)
                }
                .accessibilityFocused(navigator.focus, equals: entry.id)
            }
            LoadStateSection(phase: model.phase, isEmpty: model.entries.isEmpty, emptyText: "Ni zadetkov") {
                await model.load(search: text, again: true)
            }
            if model.hasMore, !model.entries.isEmpty {
                Button("Naloži več", systemImage: "ellipsis.circle", action: loadMore)
            }
        } screen: { (destination: RadioDestination) in
            RadioDestinationView(destination: destination)
        }
        .navigationTitle(directory.title)
        .searchable(text: $text, prompt: "Išči na seznamu")
        .autocorrectionDisabled()
        .refreshable { await model.load(search: text, again: true) }
        .task(id: text) { await search() }
    }

    private func search() async {
        // Typing asks the catalog once, not for every letter.
        if model.phase != .idle, (try? await Task.sleep(for: .milliseconds(400))) == nil { return }
        await model.load(search: text)
    }

    private func loadMore() {
        Task {
            let count = await model.loadMore()
            if model.phase == .loaded { BroadcastAnnouncement.post(String(localized: "Dodane vrstice: \(count)")) }
        }
    }
}
