import SwiftUI

struct VaultCatalogSection: View {
    let model: VaultModel

    var body: some View {
        Section {
            ForEach(model.titles) { title in
                NavigationLink {
                    VaultTitleView(title: title, model: model)
                } label: {
                    VaultTitleLabel(title: title, model: model)
                }
                .swipeActions {
                    VaultPlayAction(title: title, model: model)
                    VaultDownloadAction(title: title, model: model)
                }
            }
            if model.isLoading {
                ProgressView("Nalaganje")
            } else if let error = model.catalogError {
                Text(error.localizedDescription)
                Button("Poskusi znova", systemImage: "arrow.clockwise") {
                    Task { await retry() }
                }
            } else if model.titles.isEmpty {
                Text(model.query.isEmpty ? "Ni nedavno dodanih naslovov." : "Ni zadetkov. Poskusi z drugim iskalnim nizom ali drugo vrsto vsebine.")
            } else if model.hasMore {
                Button("Naloži več zadetkov", systemImage: "ellipsis") {
                    Task { await model.loadMore() }
                }
            }
        } header: {
            if model.query.isEmpty {
                Text(model.category == .movies ? "Nedavno dodani filmi" : "Nedavno dodane serije")
            } else {
                Text("Zadetki za \(model.query)")
            }
        }
    }

    private func retry() async {
        if model.hasMore {
            await model.loadMore()
        } else {
            await model.loadCatalog(force: true)
        }
    }
}
