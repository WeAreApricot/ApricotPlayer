import SwiftUI

/// The same commands serve the visible buttons and the VoiceOver actions rotor.
struct DownloadRowActions: View {
    let record: DownloadRecord
    let cancel: () -> Void
    let retry: () -> Void
    let allowCellular: () -> Void
    let authorize: () -> Void
    let remove: () -> Void

    var body: some View {
        if record.state == .downloading {
            if record.wifiOnly == true {
                Button("Prenesi tudi prek mobilnega omrežja", action: allowCellular)
            }
            Button("Prekini", action: cancel)
                .accessibilityLabel("Prekini prenos: \(record.track.title)")
        } else {
            if record.state == .awaitingAuthorization {
                Button("Potrdi in prenesi", action: authorize)
                    .accessibilityLabel("Potrdi in prenesi: \(record.track.title)")
            } else if record.canRetry {
                Button("Ponovi", action: retry)
                    .accessibilityLabel("Ponovi prenos: \(record.track.title)")
            }
            Button("Odstrani", role: .destructive, action: remove)
                .accessibilityLabel("Odstrani prenos: \(record.track.title)")
        }
    }
}
