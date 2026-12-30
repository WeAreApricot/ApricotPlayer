import SwiftUI

/// Radio: own lists, the catalog and searching by the name of a station.
struct RadioView: View {
    @State private var text: String
    @State private var search: String

    init(query: String = "") {
        _text = State(initialValue: query)
        _search = State(initialValue: query.trimmed)
    }

    var body: some View {
        VStack(spacing: 0) {
            if search.isEmpty {
                RadioHubView()
            } else {
                StationListView(list: .search(search)).id(search)
            }
        }
        .searchable(text: $text, prompt: "Ime postaje")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { search = text.trimmed }
        .onChange(of: text) { if text.trimmed.isEmpty { search = "" } }
    }
}
