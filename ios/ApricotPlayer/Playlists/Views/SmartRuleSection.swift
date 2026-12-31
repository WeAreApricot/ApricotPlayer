import SwiftUI

struct SmartRuleSection: View {
    @Binding var rule: SmartRule
    let number: Int
    let remove: () -> Void

    var body: some View {
        Section("Pravilo \(number)") {
            Picker("Lastnost", selection: $rule.field) {
                ForEach(SmartField.allCases) { Text($0.name).tag($0) }
            }
            Picker("Pogoj", selection: $rule.comparison) {
                ForEach(rule.field.comparisons) { Text($0.name(for: rule.field)).tag($0) }
            }
            switch rule.field {
            case .daysSince:
                Stepper("Dni: \(rule.number)", value: $rule.number, in: 0...3650)
            case .downloadDays:
                Stepper("Dni od prenosa: \(rule.number)", value: $rule.number, in: 0...3650)
            case .tempo:
                if rule.comparison == .between {
                    bpmField("Od BPM", value: $rule.number)
                    bpmField("Do BPM", value: Binding(get: { rule.upper ?? rule.number }, set: { rule.upper = $0 }))
                } else {
                    bpmField("BPM", value: $rule.number)
                }
            case .playCount, .monthCount:
                Stepper("Predvajanja: \(rule.number)", value: $rule.number, in: 0...1000)
            case .minutes:
                LabeledContent("Minute") {
                    TextField("Minute", value: $rule.number, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
            case .title, .author:
                TextField("Besedilo", text: $rule.text)
            case .kind:
                Picker("Vrsta", selection: $rule.kind) {
                    ForEach(Track.Kind.smartChoices, id: \.self) { Text($0.smartName).tag($0) }
                }
            case .favorite, .later, .downloaded, .started, .episodePlayed:
                EmptyView()
            }
            Button("Odstrani pravilo \(number)", systemImage: "minus.circle", role: .destructive, action: remove)
        }
    }

    private func bpmField(_ title: LocalizedStringKey, value: Binding<Int>) -> some View {
        LabeledContent(title) {
            TextField(title, value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }
}
