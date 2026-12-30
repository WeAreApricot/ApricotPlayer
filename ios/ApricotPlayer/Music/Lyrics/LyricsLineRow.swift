import SwiftUI

struct LyricsLineRow: View {
    let line: LyricsLine
    let model: LyricsModel
    let play: (Double) -> Void

    var body: some View {
        if let seconds = line.seconds {
            let isCurrent = model.currentID == line.id
            Button { play(seconds) } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(line.text)
                        .fontWeight(isCurrent ? .bold : .regular)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    if isCurrent {
                        Image(systemName: "speaker.wave.2")
                            .foregroundStyle(.tint)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(line.text)
            .accessibilityHint("Predvaja od te vrstice.")
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default) { play(seconds) }
        } else {
            Text(line.text)
        }
    }
}
