import AppIntents
import SwiftUI

/// Where iOS offers ApricotPlayer outside the app.
struct SystemIntegrationView: View {
    var body: some View {
        List {
            Section {
                ShortcutsLink()
            } header: {
                Text("Siri in Bližnjice")
            } footer: {
                Text("V aplikaciji Bližnjice so ukazi za nadaljevanje, premor, skoke, zaznamek, časovnik, zadnjo epizodo, postajo, seznam in razdelke. Siri ne podpira slovenščine, zato ukaze izgovoriš v angleščini, na primer: Resume ApricotPlayer. Svoji bližnjici lahko daš poljubno ime.")
            }
            Section("Gumb za dejanje") {
                Text("V nastavitvah iPhona odpri Gumb za dejanje, izberi Bližnjica in nato ukaz ApricotPlayerja.")
            }
            Section("Pripomočki in nadzorno središče") {
                Text("Pripomoček Nadaljuj dodaš na začetni ali zaklenjeni zaslon. V nadzorno središče lahko dodaš predvajanje s premorom in zaznamek.")
            }
            Section("Deljenje") {
                Text("V drugi aplikaciji izberi Deli in nato ApricotPlayer. Zvok, video ali neposredna povezava te počaka ob naslednjem odprtju.")
            }
        }
        .navigationTitle("Siri in pripomočki")
    }
}
