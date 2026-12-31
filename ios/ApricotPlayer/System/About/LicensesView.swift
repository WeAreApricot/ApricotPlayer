import SwiftUI

struct LicensesView: View {
    var body: some View {
        List {
            Section {
                Text("ApricotPlayer je prosto programje z odprto kodo pod licenco GNU GPL, različica 3. Uporabljaš, preučuješ, spreminjaš in deliš ga lahko pod pogoji te licence. Program je brez vsakršnega jamstva.")
                NavigationLink("Besedilo licence GNU GPL 3") { LicenseTextView(title: "GNU GPL 3", file: "LICENSE") }
                if let source = URL(string: "https://github.com/WeAreApricot/ApricotPlayer") {
                    Link("Izvorna koda na GitHubu", destination: source)
                }
            }
            Section {
                NavigationLink("Knjižnice in njihove licence") { LicenseTextView(title: "Knjižnice", file: "ThirdPartyNotices.txt") }
            } header: {
                Text("Delo drugih avtorjev")
            } footer: {
                Text("Besedila licenc so v angleščini.")
            }
        }
        .navigationTitle("Licence")
    }
}
