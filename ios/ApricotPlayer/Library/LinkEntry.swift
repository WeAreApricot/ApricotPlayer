import SwiftUI

struct LinkEntry: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var address = ""
    @State private var title = ""
    @State private var invalid = false
    @FocusState private var typing: Bool
    @AccessibilityFocusState private var errorFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Naslov povezave", text: $address)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($typing).accessibilityIdentifier("link.address")
                    TextField("Ime po želji", text: $title)
                } footer: {
                    Text("Vnesi neposredno povezavo do zvočne datoteke, videa ali toka HLS.")
                }
                if invalid {
                    Text("Preveri naslov. Uporabi neposredno povezavo brez uporabniškega imena ali gesla. Naslov s prijavo dodaj med Moje postaje ali v IPTV.")
                        .accessibilityFocused($errorFocused)
                        .onAppear { errorFocused = true }
                }
                if let url = OnlineService.link(address), let service = OnlineService.of(url) {
                    ServiceLink(service: service, url: url)
                } else {
                    Button("Predvajaj", systemImage: "play.fill") { submit(play: true) }
                    Button("Shrani za pozneje", systemImage: "clock") { submit(play: false) }
                        .accessibilityIdentifier("link.save")
                }
            }
            .navigationTitle("Odpri povezavo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } } }
            .onAppear { typing = true }
        }
    }

    private func submit(play: Bool) {
        guard let track = MediaImport.direct(address, name: title) else {
            invalid = true
            typing = false
            errorFocused = true
            return
        }
        dismiss()
        if play { player.play(track) }
        else if !library.later.contains(where: { $0.id == track.id }) { library.toggleLater(track) }
    }
}
