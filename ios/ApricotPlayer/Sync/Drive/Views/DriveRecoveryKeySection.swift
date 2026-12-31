import SwiftUI
import UniformTypeIdentifiers

struct DriveRecoveryKeySection: View {
    let key: String

    var body: some View {
        Section {
            Text(key)
                .font(.body.monospaced())
                .speechSpellsOutCharacters()
                .accessibilityLabel("Obnovitveni ključ")
                .accessibilityValue(key)
                .privacySensitive()
            Button("Kopiraj ključ", systemImage: "doc.on.doc", action: copy)
        } footer: {
            Text("Ključ shrani na varno, na primer v upravitelja gesel. Če pozabiš geslo, ključ odklene tvoje podatke. Google ga nikoli ne prejme. V odložišču ostane 10 minut in samo na tem iPhonu.")
        }
    }

    private func copy() {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: key]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(600)]
        )
        AccessibilityNotification.Announcement(String(localized: "Obnovitveni ključ je kopiran.")).post()
    }
}
