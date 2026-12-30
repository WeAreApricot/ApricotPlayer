import SwiftUI

struct TransportButton: View {
    let title: LocalizedStringResource
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.title)
                .frame(minWidth: 56, minHeight: 56)
                .contentShape(.rect)
        }
    }
}
