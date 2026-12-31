import SwiftUI

/// Downloaded titles, available without a connection or an account.
struct VaultSavedView: View {
    let model: VaultModel

    var body: some View {
        List {
            if unfinished.isEmpty == false {
                Section("Prenosi") {
                    ForEach(unfinished) { job in link(job.title) }
                }
            }
            if model.saved.isEmpty == false {
                Section("Pripravljeno za poslušanje") {
                    ForEach(model.saved) { saved in link(saved.title) }
                }
            }
        }
        .overlay {
            if model.saved.isEmpty, unfinished.isEmpty {
                ContentUnavailableView(
                    "Ni prenesenih naslovov",
                    systemImage: "arrow.down.circle",
                    description: Text("V katalogu odpri film ali serijo in izberi Prenesi za poslušanje.")
                )
            }
        }
        .navigationTitle("Na napravi")
        .vaultSignIn(model)
    }

    private var unfinished: [VaultJob] {
        model.jobs.values.sorted { $0.title.name.localizedStandardCompare($1.title.name) == .orderedAscending }
    }

    private func link(_ title: VaultTitle) -> some View {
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
}
