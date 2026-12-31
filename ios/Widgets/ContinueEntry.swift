import WidgetKit

struct ContinueEntry: TimelineEntry {
    let date: Date
    let state: ListeningState

    /// Whole minutes, spoken well by VoiceOver without a running clock.
    var remaining: LocalizedStringResource? {
        if state.isLive { return "V živo" }
        guard let seconds = state.remaining(at: date) else { return nil }
        guard seconds >= 60 else { return "Manj kot minuta do konca" }
        let time = Duration.seconds(Int(seconds / 60) * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return "Do konca še \(time)"
    }
}
