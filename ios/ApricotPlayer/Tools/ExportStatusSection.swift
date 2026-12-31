import SwiftUI

/// Shows the shared export in every tool. Its first row stays in place when work ends.
struct ExportStatusSection: View {
    private enum FocusTarget: Hashable { case status, cancel }

    @Environment(Library.self) private var library
    @State private var center = ExportCenter.shared
    @AccessibilityFocusState private var focus: FocusTarget?

    var body: some View {
        if center.isRunning || !center.summary.isEmpty {
            Section("Izvoz") {
                VStack(alignment: .leading) {
                    if center.isRunning {
                        ProgressView(value: center.progress) {
                            if center.currentTitle.isEmpty {
                                Text("Pripravljam datoteke")
                            } else {
                                Text("Izvažam \(center.currentTitle)")
                            }
                        }
                    } else {
                        Text(center.summary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityFocused($focus, equals: .status)
                .onChange(of: focus) { center.isCancelFocused = focus == .cancel }
                .onChange(of: center.isRunning, exportStateChanged)

                if center.isRunning {
                    Button("Prekliči izvoz", systemImage: "xmark", role: .destructive, action: center.cancel)
                        .accessibilityFocused($focus, equals: .cancel)
                }
                ForEach(center.failures) { failure in
                    VStack(alignment: .leading) {
                        Text(failure.title)
                        Text(failure.message)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                ForEach(library.latest(center.results)) { track in
                    TrackRow(track: track)
                }
            }
        }
    }

    private func exportStateChanged(wasRunning: Bool, isRunning: Bool) {
        // The focused button is going away, so continue on the summary that replaces it.
        if wasRunning, !isRunning, center.isCancelFocused {
            center.isCancelFocused = false
            focus = .status
        }
    }
}
