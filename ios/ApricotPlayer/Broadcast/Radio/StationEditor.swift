import SwiftUI

struct StationEditor: View {
    let station: Station?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var address: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(station: Station?) {
        self.station = station
        _name = State(initialValue: station?.name ?? "")
        _address = State(initialValue: station.map(RadioStore.shared.typedAddress) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ime postaje", text: $name)
                    TextField("Naslov toka", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .privacySensitive()
                } footer: {
                    Text("Naslov je lahko tudi seznam .pls ali .m3u. Naslov s prijavo se shrani samo v obroč ključev tega iPhona.")
                }
            }
            .navigationTitle(station == nil ? "Dodaj postajo" : "Uredi postajo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Shrani", action: save).disabled(isSaving) }
            }
            .errorAlert($errorMessage)
        }
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await RadioStore.shared.saveStation(name: name, address: address, replacing: station)
                BroadcastAnnouncement.post(String(localized: "Postaja je shranjena."))
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
