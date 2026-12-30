import Foundation
import SwiftUI

extension Player {
    func enqueue(_ track: Track, next: Bool) {
        let wasEmpty = current == nil
        queue.add(library.latest([track])[0], next: next)
        if wasEmpty { prepareIdle() }
        updateNowPlaying()
        announce(next ? String(localized: "Dodano kot naslednje") : String(localized: "Dodano v vrsto"), short: String(localized: "Dodano"))
    }

    func playEntry(_ id: UUID) {
        guard queue.index(of: id) != nil else { return }
        if id == queue.currentID {
            resume()
        } else {
            change(to: id, autoplay: true)
        }
    }

    func moveEntries(from source: IndexSet, to destination: Int) {
        queue.move(fromOffsets: source, toOffset: destination)
        updateNowPlaying()
    }

    func shiftEntry(_ id: UUID, by offset: Int) {
        announceMove(to: queue.shift(id, by: offset))
    }

    func moveEntryNext(_ id: UUID) {
        announceMove(to: queue.moveNext(id))
    }

    private func announceMove(to index: Int?) {
        guard let index else { return }
        updateNowPlaying()
        announce(String(localized: "Premaknjeno na mesto \(index + 1) od \(queue.entries.count)"), short: String(localized: "Mesto \(index + 1)"))
    }

    func removeEntries(_ ids: Set<UUID>) {
        let removesCurrent = queue.currentID.map(ids.contains) ?? false
        guard removesCurrent else {
            queue.remove(ids)
            updateNowPlaying()
            return
        }
        let wasPlaying = isPlaying
        savePosition()
        closeItem()
        queue.remove(ids)
        if current == nil {
            stop()
        } else {
            open(autoplay: wasPlaying)
        }
    }

    func clearUpcoming() {
        queue.removeUpcoming()
        updateNowPlaying()
    }

    func clearQueue() {
        removeEntries(Set(queue.entries.map(\.id)))
    }

    func shuffleUpcoming() {
        var generator = SystemRandomNumberGenerator()
        queue.shuffleUpcoming(using: &generator)
        updateNowPlaying()
        announce(String(localized: "Preostala vrsta je premešana"), short: String(localized: "Premešano"))
    }

    /// One short confirmation for speech and braille. `short` is said instead when the listener chose short announcements.
    func announce(_ text: String, short: String? = nil) {
        Announcer.post(text, short: short)
    }
}
