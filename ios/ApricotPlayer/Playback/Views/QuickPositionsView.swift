import SwiftUI

struct QuickPositionsView: View {
    var body: some View {
        List {
            Section {
                ForEach(QuickPositions.slots, id: \.self) { QuickPositionRow(slot: $0) }
            } footer: {
                Text("Prazno mesto shrani trenutni položaj, zasedeno skoči nanj. Druge možnosti so med dejanji vrstice.")
            }
        }
        .navigationTitle("Hitri položaji")
    }
}
