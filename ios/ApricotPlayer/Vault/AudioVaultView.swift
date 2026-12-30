import SwiftUI

/// The AudioVault catalog, downloads and account. Push it inside an existing `NavigationStack`.
struct AudioVaultView: View {
    @State private var model = VaultModel.shared

    var body: some View {
        List {
            Section {
                Picker("Vrsta vsebine", selection: $model.category) {
                    Text("Filmi").tag(VaultCategory.movies)
                    Text("Serije").tag(VaultCategory.shows)
                }
                .pickerStyle(.segmented)
                NavigationLink {
                    VaultSavedView(model: model)
                } label: {
                    LabeledContent("Na napravi", value: model.saved.count, format: .number)
                }
            }
            VaultCatalogSection(model: model)
            VaultAccountSection(model: model)
        }
        .navigationTitle("AudioVault")
        .searchable(text: $model.searchText, prompt: "Išči filme in serije z zvočnim opisom")
        .onSubmit(of: .search, model.submitSearch)
        .refreshable { await model.loadCatalog(force: true) }
        .task { await model.prepare() }
        .task(id: model.request) { await model.loadCatalog() }
        .vaultSignIn(model)
    }
}
