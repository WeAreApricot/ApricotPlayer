import Foundation

/// Short commands for the player screen, the keyboard and VoiceOver actions.
extension Player {
    // MARK: Jumps

    func seek(toPercent percent: Int) {
        guard canSeek, let duration = shownDuration else { return }
        seekShown(to: duration * Double(min(max(percent, 0), 100)) / 100)
    }

    var percent: Int {
        guard let duration = shownDuration, duration > 0 else { return 0 }
        return Int((min(shownElapsed / duration, 1) * 100).rounded())
    }

    /// Plays an entry by its place in the queue, counted from one.
    func playEntry(number: Int) {
        guard queue.entries.indices.contains(number - 1) else { return }
        playEntry(queue.entries[number - 1].id)
    }

    // MARK: Quick positions

    func setQuickPosition(_ slot: Int) {
        guard canSeek, let current else {
            announce(String(localized: "Pri tej vsebini hitri položaji niso na voljo"))
            return
        }
        quickPositions[slot, current] = elapsed
        announce(String(localized: "Hitri položaj \(slot) je nastavljen na \(PlaybackTime.spoken(elapsed))"), short: String(localized: "Položaj \(slot) nastavljen"))
    }

    func openQuickPosition(_ slot: Int) {
        guard let current, let seconds = quickPositions[slot, current] else {
            announce(String(localized: "Hitri položaj \(slot) je prazen"))
            return
        }
        guard canSeek else { return }
        seek(to: seconds)
        announce(String(localized: "Hitri položaj \(slot), \(PlaybackTime.spoken(seconds))"), short: PlaybackTime.spoken(seconds))
    }

    // MARK: Spoken on request

    func announceTitle() {
        guard let current else { return announceNothing() }
        announce(streamTitle ?? current.title)
    }

    func announceElapsed() {
        guard current != nil else { return announceNothing() }
        announce(isLive ? String(localized: "V živo") : String(localized: "Preteklo je \(PlaybackTime.spoken(shownElapsed))"),
                 short: isLive ? nil : PlaybackTime.spoken(shownElapsed))
    }

    func announceRemaining() {
        guard current != nil else { return announceNothing() }
        guard !isLive, duration != nil else {
            announce(isLive ? String(localized: "V živo") : String(localized: "Dolžina še ni znana"))
            return
        }
        announce(String(localized: "Preostane \(PlaybackTime.spoken(remaining(from: shownElapsed)))"), short: PlaybackTime.spoken(remaining(from: shownElapsed)))
    }

    private func announceNothing() {
        announce(String(localized: "Nič se ne predvaja"))
    }

    /// Takes a position as it is shown, which in audiobook mode counts within the chapter.
    func remaining(from position: Double) -> Double {
        let seconds = max((shownDuration ?? 0) - position, 0)
        return preferences.remainingAtRate ? seconds / effectiveRate : seconds
    }

    // MARK: Speed and pitch

    func setPitch(_ semitones: Int) {
        let range = PlaybackSound.pitchRange
        sound.value.pitch = min(max(semitones, range.lowerBound), range.upperBound)
    }

    /// From the keyboard, where no control on the screen speaks the new value.
    func changePitch(by semitones: Int) {
        setPitch(sound.value.pitch + semitones)
        announce(String(localized: "Višina \(ToolText.semitones(Double(sound.value.pitch)))"), short: ToolText.semitones(Double(sound.value.pitch)))
    }

    func changeRate(by amount: Double) {
        rate += amount
        announce(String(localized: "Hitrost \(PlaybackTime.rate(rate))"), short: PlaybackTime.rate(rate))
    }

    func resetSpeedAndPitch() {
        rate = 1
        sound.value.pitch = sound.value.defaultPitch
        announce(String(localized: "Hitrost in višina sta ponastavljeni"), short: String(localized: "Ponastavljeno"))
    }

    /// Asks the app to show the player, for example after Picture in Picture closes.
    func requestPresentation() { presentationRequests += 1 }
}
