import SwiftUI

struct DriveFinishedStep: View {
    let key: String?
    @AccessibilityFocusState private var isHeadingFocused: Bool

    var body: some View {
        List {
            Section {
                Group {
                    if key == nil {
                        Text("iPhone čaka na odobritev. Na računalniku odpri Sinhronizacija in varnostne kopije, Naprave in ga odobri. Nato tukaj izberi Sinhroniziraj zdaj.")
                    } else {
                        Text("iPhone je povezan. Shrani obnovitveni ključ.")
                    }
                }
                .accessibilityFocused($isHeadingFocused)
            }
            if let key { DriveRecoveryKeySection(key: key) }
        }
        .navigationTitle(key == nil ? "Čaka na odobritev" : "Povezano")
        .onAppear { isHeadingFocused = true }
    }
}
