import SwiftUI

struct StationEditor: View {
    let station: Station?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var address: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isAskingForHTTP = false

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
                ToolbarItem(placement: .confirmationAction) { Button("Shrani") { save(allowsHTTP: false) }.disabled(isSaving) }
            }
            .errorAlert($errorMessage)
            .httpConsentAlert(isPresented: $isAskingForHTTP) { if $0 { save(allowsHTTP: true) } }
        }
    }

    private func save(allowsHTTP: Bool) {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await RadioStore.shared.saveStation(name: name, address: address, replacing: station, allowsHTTP: allowsHTTP)
                BroadcastAnnouncement.post(String(localized: "Postaja je shranjena."))
                dismiss()
            } catch StreamError.insecure {
                isAskingForHTTP = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
