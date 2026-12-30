import SwiftUI

/// Progress and result of the shared work. The first row stays in place when the work ends.
struct TranscriptionStatusSection: View {
    private enum FocusTarget: Hashable { case status, stop }

    let track: Track
    @State private var center = TranscriptionCenter.shared
    @AccessibilityFocusState private var focus: FocusTarget?

    var body: some View {
        let isRunning = center.track?.id == track.id
        if isRunning || center.finishedTrackID == track.id {
            Section("Prepisovanje") {
                VStack(alignment: .leading) {
                    if isRunning {
                        ProgressView(value: center.fraction) {
                            switch center.phase {
                            case .preparing: Text("Pripravljam posnetek")
                            case .downloadingModel: Text("Prenašam jezikovni model")
                            case .transcribing: Text("Prepisujem govor na iPhonu")
                            }
                        }
                    } else {
                        Text(center.summary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityFocused($focus, equals: .status)
                .onChange(of: focus) { center.isStopFocused = focus == .stop }
                .onChange(of: isRunning) { wasRunning, isRunning in
                    // The focused button is going away, so continue on the summary that replaces it.
                    guard wasRunning, !isRunning, center.isStopFocused else { return }
                    center.isStopFocused = false
                    focus = .status
                }
                if isRunning {
                    Button("Ustavi prepisovanje", systemImage: "stop", action: center.stop)
                        .accessibilityFocused($focus, equals: .stop)
                }
            }
        }
    }
}
