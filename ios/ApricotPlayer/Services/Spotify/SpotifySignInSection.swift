import SwiftUI

struct SpotifySignInSection: View {
    let account: ServiceAccount

    var body: some View {
        Section {
            ServiceSignInButton(account: account)
        } footer: {
            Text("Potrebuješ Spotify Premium in aplikacijo Spotify. Zvok se predvaja v njej, ApricotPlayer jo upravlja. Med preizkušanjem Spotify dovoli samo račune, ki so dodani med preizkuševalce.")
        }
    }
}
