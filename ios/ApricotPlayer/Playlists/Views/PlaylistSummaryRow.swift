import SwiftUI

struct PlaylistSummaryRow: View {
    let playlist: Playlist
    /// A search hides neighbours, so a move would jump over unseen rows.
    let canMove: Bool
    let open: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    @Binding var export: PlaylistExport?
    let focus: AccessibilityFocusState<UUID?>.Binding

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading) {
                    Text(playlist.name)
                    Text(PlaylistText.summary(playlist.tracks))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Odpre seznam")
        .accessibilityFocused(focus, equals: playlist.id)
        // VoiceOver offers swipe actions by itself, so they are not repeated below.
        .swipeActions {
            Button("Izbriši", systemImage: "trash", action: delete).tint(.red)
            Button("Preimenuj", systemImage: "pencil", action: rename).tint(.indigo)
        }
        .accessibilityActions {
            PlaylistSummaryActions(playlist: playlist, canMove: canMove, export: $export, focus: focus)
        }
        .contextMenu {
            PlaylistSummaryActions(playlist: playlist, canMove: canMove, export: $export, focus: focus)
            Button("Preimenuj", systemImage: "pencil", action: rename)
            Button("Izbriši", systemImage: "trash", role: .destructive, action: delete)
        }
    }
}
