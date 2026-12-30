import SwiftUI

/// Controls ApricotPlayer on a computer in the same network.
struct DesktopRemoteView: View {
    private enum Field: Hashable { case code, play, status }

    @Environment(\.scenePhase) private var scenePhase
    @State private var session = RemoteSession.shared
    @State private var code = ""
    @State private var address = ""
    @State private var isInvalid = false
    @State private var attempt = 0
    @AccessibilityFocusState private var focus: Field?

    var body: some View {
        Form {
            switch session.phase {
            case .unpaired: pairing
            case .connected: RemoteControls(session: session, focus: $focus, play: .play)
            case .searching, .unreachable, .denied: status
            }
            if session.phase != .unpaired {
                Section {
                    if !session.computer.isEmpty { LabeledContent("Računalnik", value: session.computer) }
                    Button("Prekini povezavo", role: .destructive) {
                        session.disconnect()
                        focus = .code
                    }
                }
            }
        }
        .navigationTitle("Daljinski upravljalnik")
        .alert("Koda ima 12 črk in številk. Naslov je na primer 192.168.1.5.", isPresented: $isInvalid) {}
        // The search and the connection live only while this screen is shown.
        .task(id: "\(attempt) \(scenePhase == .background)") {
            if scenePhase != .background { await session.follow() }
        }
        .onChange(of: session.phase) { old, new in announce(from: old, to: new) }
    }

    @ViewBuilder private var pairing: some View {
        Section {
            TextField("Koda za povezavo", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .monospaced()
                .submitLabel(.go)
                .onSubmit(pair)
                .accessibilityFocused($focus, equals: .code)
            TextField("Naslov računalnika, če ga iPhone ne najde", text: $address)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(pair)
            Button("Poveži", action: pair).disabled(code.isEmpty)
        } footer: {
            Text("V ApricotPlayerju na računalniku odpri Nastavitve, Splošno, Predstavnostni kontrolniki in dovoli upravljanje z iPhonom. Sem vpiši prikazano kodo. Napravi morata biti v istem omrežju.")
        }
    }

    private var status: some View {
        Section {
            HStack {
                Text(statusText)
                Spacer()
                if session.phase == .searching { ProgressView().accessibilityHidden(true) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityFocused($focus, equals: .status)
        }
    }

    private var statusText: LocalizedStringResource {
        switch session.phase {
        case .denied: "V nastavitvah iPhona dovoli ApricotPlayerju dostop do lokalnega omrežja."
        case .unreachable: "Računalnik ni dosegljiv. Preveri kodo, ali je ApricotPlayer odprt in ali sta napravi v istem omrežju."
        default: "Iskanje računalnika"
        }
    }

    private func pair() {
        guard session.pair(code: code, address: address) else {
            isInvalid = true
            return
        }
        code = ""
        attempt += 1
        focus = .status
    }

    private func announce(from old: RemoteSession.Phase, to new: RemoteSession.Phase) {
        switch new {
        case .connected:
            focus = .play
            // The focus moves at the same time and would cut an ordinary announcement off.
            Announcer.post(String(localized: "Povezano"), isUrgent: true)
        case .unreachable, .denied:
            Announcer.post(String(localized: statusText))
        case .searching where old == .connected:
            focus = .status
        case .searching, .unpaired: break
        }
    }
}

/// The same order of controls as in the player of the iPhone.
private struct RemoteControls<Field: Hashable>: View {
    @Environment(Player.self) private var player
    let session: RemoteSession
    let focus: AccessibilityFocusState<Field?>.Binding
    let play: Field

    var body: some View {
        Section {
            if let playing = session.playing {
                VStack(alignment: .leading) {
                    Text(playing.title).font(.headline)
                    if !playing.artist.isEmpty { Text(playing.artist).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if let duration = playing.duration {
                    RemotePosition(position: playing.position, duration: duration, step: Double(player.preferences.sliderStep)) {
                        send(.seek($0))
                    }
                }
            } else {
                Text("Na računalniku se nič ne predvaja")
            }
            control(isPaused ? "Predvajaj" : "Premor", isPaused ? "play.fill" : "pause.fill", isPaused ? .play : .pause)
                .accessibilityFocused(focus, equals: play)
            control("Nazaj \(PlaybackTime.spoken(Double(player.preferences.skipBack)))", "gobackward", .jump(-Double(player.preferences.skipBack)))
            control("Naprej \(PlaybackTime.spoken(Double(player.preferences.skipForward)))", "goforward", .jump(Double(player.preferences.skipForward)))
            control("Prejšnja vsebina", "backward.end.fill", .previous)
            control("Naslednja vsebina", "forward.end.fill", .next)
        }
        .accessibilityAction(.magicTap) {
            if session.playing != nil { send(isPaused ? .play : .pause) }
        }
    }

    private var isPaused: Bool { session.playing?.paused ?? true }

    private func control(_ title: LocalizedStringResource, _ symbol: String, _ command: DesktopCommand) -> some View {
        Button { send(command) } label: { Label { Text(title) } icon: { Image(systemName: symbol) } }
            .disabled(session.playing == nil)
    }

    private func send(_ command: DesktopCommand) {
        Task { await session.send(command) }
    }
}

/// The position on the computer. VoiceOver moves it by the step chosen in the settings, as in the player.
private struct RemotePosition: View {
    let position: Double
    let duration: Double
    let step: Double
    let seek: (Double) -> Void
    @State private var dragged = 0.0
    @State private var isDragging = false

    var body: some View {
        let shown = min(isDragging ? dragged : position, duration)
        VStack(spacing: 4) {
            Slider(value: $dragged, in: 0...duration) { isEditing in
                isDragging = isEditing
                if !isEditing { seek(dragged) }
            }
            HStack {
                Text(PlaybackTime.clock(shown))
                Spacer()
                Text("-\(PlaybackTime.clock(duration - shown))")
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .onChange(of: position, initial: true) { if !isDragging { dragged = position } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Položaj")
        .accessibilityValue(
            Text("\(PlaybackTime.spoken(shown)) od \(PlaybackTime.spoken(duration)), preostane \(PlaybackTime.spoken(duration - shown))")
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: seek(min(shown + step, duration))
            case .decrement: seek(max(shown - step, 0))
            @unknown default: break
            }
        }
    }
}
