import SwiftUI

/// A web address or a file from Files.
struct IPTVAddressField: View {
    let title: LocalizedStringKey
    let chooseTitle: LocalizedStringKey
    @Binding var address: String
    @Binding var bookmark: Data?
    let fileName: String
    let choose: () -> Void

    var body: some View {
        if bookmark == nil {
            IPTVPrivateField(title: title, text: $address).keyboardType(.URL)
        } else {
            LabeledContent("Datoteka") { Text(fileName.isEmpty ? String(localized: "Izbrana v Datotekah") : fileName) }
            Button("Uporabi spletni naslov", systemImage: "link") { bookmark = nil }
        }
        Button(chooseTitle, systemImage: "folder", action: choose)
    }
}
