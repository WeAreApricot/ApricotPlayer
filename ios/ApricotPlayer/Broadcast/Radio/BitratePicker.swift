import SwiftUI

struct BitratePicker: View {
    let title: LocalizedStringKey
    @Binding var value: Int

    private static let rates = [32, 48, 64, 96, 128, 160, 192, 256, 320]

    var body: some View {
        Picker(title, selection: $value) {
            Text("Brez omejitve").tag(0)
            ForEach(Self.rates, id: \.self) { Text("\($0) kbps").tag($0) }
            if value != 0, !Self.rates.contains(value) { Text("\(value) kbps").tag(value) }
        }
    }
}
