import SwiftUI

struct DownloadedTrackRow: View {
    let record: DownloadRecord
    let remove: () -> Void

    var body: some View {
        TrackRow(track: record.track)
            // Read on request with the "More Content" rotor, not on every pass through the list.
            .accessibilityCustomContent("Velikost", Text(record.byteCount ?? 0, format: .byteCount(style: .file)))
            // VoiceOver offers swipe actions in its actions rotor as well.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Odstrani prenos", systemImage: "trash", role: .destructive, action: remove)
            }
    }
}
