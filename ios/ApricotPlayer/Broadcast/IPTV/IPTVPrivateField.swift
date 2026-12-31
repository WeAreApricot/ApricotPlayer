import SwiftUI

/// Text of a login: not corrected, not learned and hidden where iOS hides private content.
struct IPTVPrivateField: View {
    let title: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .privacySensitive()
    }
}
