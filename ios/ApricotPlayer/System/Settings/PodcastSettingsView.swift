import SwiftUI

/// Choices that hold for all podcasts. Each podcast has its own settings next to its episodes.
struct PodcastSettingsView: View {
    @AppStorage(DownloadLimit.key) private var limit = 0
    @AppStorage(Library.removesFinishedKey) private var removesFinished = false
    @State private var store = PodcastStore.shared

    var body: some View {
        Form {
            Section {
                Toggle("Osveži ob zagonu aplikacije", isOn: refreshesOnLaunch)
            } footer: {
                Text("Obveščanje, samodejni prenos, hitrost in preskok uvoda izbereš v nastavitvah posameznega podkasta.")
            }
            Section {
                Picker("Omejitev samodejnih prenosov", selection: $limit) {
                    ForEach(DownloadLimit.choices, id: \.self) { gigabytes in
                        if gigabytes == 0 {
                            Text("Brez omejitve")
                        } else {
                            Text(Int64(gigabytes) * 1_000_000_000, format: .byteCount(style: .file))
                        }
                    }
                }
            } footer: {
                Text("Ko je prostor porabljen, nove epizode počakajo. Prenosi, ki jih začneš sam, niso omejeni.")
            }
            Section {
                Toggle("Po poslušanju odstrani s seznama za pozneje", isOn: $removesFinished)
            }
        }
        .navigationTitle("Podkasti in prenosi")
        .task { await store.load() }
    }

    private var refreshesOnLaunch: Binding<Bool> {
        Binding { store.library.refreshesOnLaunch == true } set: { store.setRefreshesOnLaunch($0) }
    }
}
