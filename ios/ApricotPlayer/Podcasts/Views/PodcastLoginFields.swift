import SwiftUI

struct PodcastLoginFields: View {
    @Binding var user: String
    @Binding var password: String

    var body: some View {
        TextField("Uporabniško ime", text: $user)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        SecureField("Geslo", text: $password)
            .textContentType(.password)
    }
}
