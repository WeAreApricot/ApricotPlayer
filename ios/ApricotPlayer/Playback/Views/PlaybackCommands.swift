import SwiftUI

/// Hardware keyboard commands of the whole app. Holding Command shows them where the system has that overlay.
///
/// All of them use Command. Control with Option and Caps Lock belong to VoiceOver, and plain keys to text and lists.
struct PlaybackCommands: Commands {
    let player: Player

    var body: some Commands {
        CommandMenu("Predvajanje") {
            Button("Predvajaj ali premor", action: player.toggle).keyboardShortcut("p")
            Button("Ustavi predvajanje", action: player.stopSoftly).keyboardShortcut("s", modifiers: [.command, .shift])
            Section {
                Button("Skok nazaj", action: player.skipBack).keyboardShortcut(.leftArrow)
                Button("Skok naprej", action: player.skipForward).keyboardShortcut(.rightArrow)
                Button("Prejšnja vsebina", action: player.previous).keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
                Button("Naslednja vsebina", action: player.next).keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                Button("Prejšnje poglavje", action: player.previousChapter).keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("Naslednje poglavje", action: player.nextChapter).keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Button("Razveljavi skok", action: player.undoJump).keyboardShortcut("u")
                Button("Dodaj zaznamek", action: player.addBookmark).keyboardShortcut("d")
            }
            Section {
                Button("Povej pretečeni čas", action: player.announceElapsed).keyboardShortcut("e")
                Button("Povej preostali čas", action: player.announceRemaining).keyboardShortcut("r")
                Button("Povej naslov", action: player.announceTitle).keyboardShortcut("t")
            }
        }
        CommandMenu("Zvok") {
            Button("Glasneje") { player.changeVolume(by: 5) }.keyboardShortcut(.upArrow)
            Button("Tišje") { player.changeVolume(by: -5) }.keyboardShortcut(.downArrow)
            Button("Hitreje") { player.changeRate(by: 0.05) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Počasneje") { player.changeRate(by: -0.05) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("Višji ton") { player.changePitch(by: 1) }.keyboardShortcut(.upArrow, modifiers: [.command, .shift])
            Button("Nižji ton") { player.changePitch(by: -1) }.keyboardShortcut(.downArrow, modifiers: [.command, .shift])
            Button("Ponastavi hitrost in višino", action: player.resetSpeedAndPitch)
                .keyboardShortcut("r", modifiers: [.command, .shift])
        }
        CommandMenu("Hitri položaji") {
            ForEach(QuickPositions.slots, id: \.self) { slot in
                Button("Skoči na hitri položaj \(slot)") { player.openQuickPosition(slot) }
                    .keyboardShortcut(key(slot))
            }
            ForEach(QuickPositions.slots, id: \.self) { slot in
                Button("Nastavi hitri položaj \(slot)") { player.setQuickPosition(slot) }
                    .keyboardShortcut(key(slot), modifiers: [.command, .option])
            }
        }
    }

    /// Zero is the tenth place, as on the keyboard.
    private func key(_ slot: Int) -> KeyEquivalent {
        KeyEquivalent(Character(String(slot % 10)))
    }
}
