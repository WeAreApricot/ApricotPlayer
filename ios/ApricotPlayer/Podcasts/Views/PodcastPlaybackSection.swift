import SwiftUI

struct PodcastPlaybackSection: View {
    @Binding var rule: PodcastPlaybackRule

    var body: some View {
        Section {
            Picker("Hitrost", selection: $rule.speed) {
                Text("Kot v predvajalniku").tag(Double?.none)
                ForEach(speeds, id: \.self) { Text(PlaybackTime.rate($0)).tag(Double?.some($0)) }
            }
            SecondsPicker(title: "Preskoči uvod", choices: choices(with: rule.intro), selection: $rule.intro)
            SecondsPicker(title: "Preskoči zaključek", choices: choices(with: rule.outro), selection: $rule.outro)
        } header: {
            Text("Predvajanje")
        } footer: {
            Text("Velja za vse epizode tega podkasta.")
        }
    }

    // A value from the computer may be between the usual steps and must stay selectable.
    private var speeds: [Double] { Set(PodcastPlaybackRule.speeds + [rule.speed].compactMap(\.self)).sorted() }

    private func choices(with value: Int) -> [Int] { Set(PodcastPlaybackRule.trimChoices + [value]).sorted() }
}
