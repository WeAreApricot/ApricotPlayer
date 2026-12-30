import Foundation

/// One of the tempos a recording can have, and where it comes from.
struct TempoChoice: Identifiable, Hashable, Sendable {
    enum Origin: Sendable {
        case agreed, section, named, known, double, half
    }

    let bpm: Double
    let origin: Origin

    var id: Double { bpm }

    var explanation: LocalizedStringResource {
        switch origin {
        case .agreed: "Izmerjen v več delih posnetka"
        case .section: "Izmerjen v enem delu posnetka"
        case .named: "Zapisan v datoteki"
        case .known: "Trenutni tempo"
        case .double: "Dvakrat hitreje"
        case .half: "Pol počasneje"
        }
    }
}
