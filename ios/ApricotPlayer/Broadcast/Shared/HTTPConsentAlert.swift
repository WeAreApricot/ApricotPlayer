import SwiftUI

extension View {
    /// Asks once whether a source with a login may use HTTP. The answer is
    /// saved with the source.
    func httpConsentAlert(isPresented: Binding<Bool>, answer: @escaping (Bool) -> Void) -> some View {
        alert("Nezaščitena povezava", isPresented: isPresented) {
            Button("Vseeno uporabi HTTP") { answer(true) }
            Button("Ne dovoli", role: .cancel) { answer(false) }
        } message: {
            Text("Ta vir uporablja HTTP. Uporabniško ime, geslo in to, kar predvajaš, je mogoče prebrati v omrežju. Če ponudnik omogoča HTTPS, raje uporabi naslov, ki se začne s https://.")
        }
    }
}
