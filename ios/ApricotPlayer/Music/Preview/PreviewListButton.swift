import SwiftUI

/// Opens the preview of a whole list in the order the listener sees.
struct PreviewListButton: View {
    let tracks: [Track]
    @State private var isPresented = false
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        Button("Predogled seznama", systemImage: "waveform.badge.magnifyingglass") { isPresented = true }
            .accessibilityFocused($isFocused)
            .sheet(isPresented: $isPresented, onDismiss: { isFocused = true }) {
                PreviewListView(tracks: tracks.filter(QuickPreview.supports))
            }
    }
}
