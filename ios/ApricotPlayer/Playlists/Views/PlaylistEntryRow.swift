import SwiftUI

/// Acts on this occurrence, not on the track, because a playlist may hold the same track twice.
struct PlaylistEntryRow: View {
    let row: PlaylistRow
    let tracks: [Track]
    let isEditing: Bool
    /// A search hides neighbours and a sorted list shows another order, so a move would not do what it says.
    let canMove: Bool
    let tempo: TrackRowTempo?
    let focus: AccessibilityFocusState<PlaylistFocus?>.Binding
    let move: (PlaylistMove) -> Void
    let remove: () -> Void

    var body: some View {
        let moves = canMove ? PlaylistMove.available(at: row.index, count: tracks.count) : []
        // One container keeps the row's identity when editing starts and ends.
        VStack(alignment: .leading) {
            if isEditing {
                Text(row.entry.track.title)
                if !row.entry.track.subtitle.isEmpty {
                    Text(row.entry.track.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                TrackRow(track: row.entry.track, context: tracks, index: row.index, tempo: tempo)
            }
        }
        .accessibilityFocused(focus, equals: .entry(row.id))
        // VoiceOver offers swipe actions by itself, so only the others are named below.
        .swipeActions(edge: .trailing) {
            Button("Odstrani s seznama", systemImage: "minus.circle", action: remove).tint(.red)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            ForEach(moves.filter { $0 == .up || $0 == .down }) { step in
                Button(step.title, systemImage: step.symbol) { move(step) }
            }
        }
        .accessibilityActions {
            ForEach(moves.filter { $0 == .top || $0 == .bottom }) { step in
                Button(step.title) { move(step) }
            }
        }
    }
}
