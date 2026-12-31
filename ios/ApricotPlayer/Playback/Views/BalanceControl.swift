import SwiftUI

struct BalanceControl: View {
    @Binding var balance: Int

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent("Ravnovesje", value: text)
            Slider(value: position, in: -100...100, step: 10) { Text("Ravnovesje") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ravnovesje")
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: balance = min(balance + 10, 100)
            case .decrement: balance = max(balance - 10, -100)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Na sredino") { balance = 0 }
    }

    private var text: String {
        let share = PlaybackVolume.text(abs(balance))
        return switch balance {
        case 0: String(localized: "Na sredini")
        case ..<0: String(localized: "\(share) levo")
        default: String(localized: "\(share) desno")
        }
    }

    private var position: Binding<Double> {
        Binding { Double(balance) } set: { balance = Int($0.rounded()) }
    }
}
