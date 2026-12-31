import SwiftUI

struct SecondsPicker: View {
    let title: LocalizedStringResource
    let choices: [Int]
    @Binding var selection: Int

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(choices, id: \.self) { seconds in
                if seconds == 0 {
                    Text("Izklopljeno")
                } else {
                    Text(PlaybackTime.spoken(Double(seconds)))
                }
            }
        }
    }
}
