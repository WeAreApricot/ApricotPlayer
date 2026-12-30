import SwiftUI

/// Measuring is shown inside the list, so it neither covers the list nor takes the focus.
struct TempoStatusSection: View {
    let sorting: ListSorting
    let finished: () -> Void
    @AccessibilityFocusState private var isButtonFocused: Bool
    @AccessibilityFocusState private var isStatusFocused: Bool

    var body: some View {
        if sorting.usesTempo {
            Section {
                status
                    .accessibilityFocused($isStatusFocused)
                if sorting.progress != nil || !sorting.pending.isEmpty {
                    // One button for both commands keeps the focus when it changes.
                    Button(sorting.progress == nil ? "Izmeri tempo" : "Prekini merjenje",
                           systemImage: sorting.progress == nil ? "metronome" : "stop.circle", action: toggle)
                        .accessibilityFocused($isButtonFocused)
                }
            } footer: {
                if sorting.progress == nil, !sorting.pending.isEmpty {
                    if sorting.hasFolderFiles {
                        Text("Tempo se izmeri v treh delih vsake datoteke. Datoteke, ki so v oblaku ali na strežniku, se za to prenesejo. Zvok ne zapusti naprave.")
                    } else {
                        Text("Tempo se izmeri v treh delih vsake datoteke. Zvok ne zapusti naprave.")
                    }
                }
            }
            .onChange(of: sorting.pending.isEmpty) { _, isEmpty in
                // The button disappears with the last file.
                if isEmpty, isButtonFocused { isStatusFocused = true }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let progress = sorting.progress {
            ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                Text("Merim tempo")
            } currentValueLabel: {
                Text("\(progress.done) od \(progress.total)")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Merim tempo")
            .accessibilityValue("\(progress.done) od \(progress.total)")
        } else if !sorting.pending.isEmpty {
            Text("Tempo še ni izmerjen. Število datotek: \(sorting.pending.count)")
        } else if sorting.unknownCount > 0 {
            Text("Brez znanega tempa: \(sorting.unknownCount)")
        } else {
            Text("Tempo je znan pri vseh posnetkih.")
        }
    }

    private func toggle() {
        if sorting.progress == nil { sorting.measure(finished: finished) } else { sorting.cancelMeasuring() }
    }
}
