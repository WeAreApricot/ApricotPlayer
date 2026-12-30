import SwiftUI

struct ChapterRow: View {
    let chapter: Chapter
    let isCurrent: Bool
    @Environment(Player.self) private var player

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading) {
                    Text(chapter.title)
                    Text(PlaybackTime.clock(chapter.start))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isCurrent {
                    Image(systemName: "speaker.wave.2.fill")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chapter.title)
        .accessibilityValue(PlaybackTime.spoken(chapter.start))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }

    private func open() { player.openChapter(chapter) }
}
