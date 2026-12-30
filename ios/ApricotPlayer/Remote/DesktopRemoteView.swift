import SwiftUI

struct DesktopRemoteView: View {
    @Environment(Player.self) private var player
    @State private var code = ""
    @State private var sending = false
    @State private var failed = false
    @State private var work: Task<Void, Never>?
    @AccessibilityFocusState private var focus: DesktopRemote.Command?
    @State private var session = RemoteSession.shared

    var body: some View {
        Form {
            if let remote = session.remote {
                Section {
                    control("Predvajaj", "play.fill", .play, remote)
                    control("Premor", "pause.fill", .pause, remote)
                    control("Prejšnji posnetek", "backward.end.fill", .previous, remote)
                    control("Naslednji posnetek", "forward.end.fill", .next, remote)
                    control("Skok nazaj", "gobackward", .back, remote)
                    control("Skok naprej", "goforward", .forward, remote)
                }
                Section {
                    LabeledContent("Računalnik", value: remote.address.debugDescription)
                    Button("Prekini povezavo") { session.remote = nil }
                }
            } else {
                Section {
                    SecureField("Koda za povezavo", text: $code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Poveži") {
                        guard let remote = DesktopRemote(code) else { failed = true; return }
                        send(.ping, to: remote)
                    }
                    .disabled(code.isEmpty)
                } footer: {
                    Text("V istem omrežju Wi-Fi v Windows zaženi ApricotRemote.ps1 in sem prilepi kodo.")
                }
            }
            if sending { ProgressView() }
        }
        .disabled(sending)
        .navigationTitle("Daljinski upravljalnik")
        .alert("Povezava ni uspela. Poskusi znova.", isPresented: $failed) {}
        .onDisappear { work?.cancel() }
    }

    private func control(_ title: LocalizedStringResource, _ symbol: String, _ command: DesktopRemote.Command,
                         _ remote: DesktopRemote) -> some View {
        Button(title, systemImage: symbol) { send(command, to: remote) }
            .accessibilityFocused($focus, equals: command)
    }

    private func send(_ command: DesktopRemote.Command, to remote: DesktopRemote) {
        guard !sending else { return }
        sending = true
        work = Task {
            defer { sending = false }
            let success = await remote.send(command, step: player.preferences.sliderStep)
            guard !Task.isCancelled else { return }
            if !success { failed = true; return }
            if command == .ping {
                code = ""
                session.remote = remote
                focus = .play
                Announcer.post(String(localized: "Povezano"))
            }
        }
    }
}

@MainActor @Observable private final class RemoteSession {
    static let shared = RemoteSession()
    var remote: DesktopRemote?
}
