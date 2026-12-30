import SwiftUI

/// Acts on this occurrence, not on the track, because the same track may be queued twice.
struct QueueRow: View {
    let entry: QueueEntry
    let index: Int
    let focusedEntry: AccessibilityFocusState<UUID?>.Binding
    @Environment(Player.self) private var player

    var body: some View {
        Button(action: play) {
            HStack {
                VStack(alignment: .leading) {
                    Text(entry.track.title)
                    if !entry.track.subtitle.isEmpty {
                        Text(entry.track.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if isCurrent {
                        Label("Trenutno", systemImage: "speaker.wave.2.fill")
                            .font(.subheadline)
                            .foregroundStyle(.tint)
                    }
                }
                Spacer()
                if let duration = entry.track.duration {
                    Text(PlaybackTime.clock(duration))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(PlaybackTime.spoken(duration))
                }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .contextMenu { QueueRowActions(entry: entry, index: index, moved: keepFocus, remove: remove) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityActions { QueueRowActions(entry: entry, index: index, moved: keepFocus, remove: remove) }
        .accessibilityFocused(focusedEntry, equals: entry.id)
    }

    private var isCurrent: Bool { entry.id == player.queue.currentID }

    private func play() { player.playEntry(entry.id) }

    private func keepFocus() { focusedEntry.wrappedValue = entry.id }

    private func remove() {
        let entries = player.queue.entries
        let neighbor = entries.indices.contains(index + 1) ? entries[index + 1].id : entries.prefix(index).last?.id
        player.removeEntries([entry.id])
        focusedEntry.wrappedValue = neighbor
    }
}
