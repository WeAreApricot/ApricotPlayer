import Foundation

enum AudioExportQuality: String, CaseIterable, Identifiable, Sendable {
    case speech, standard, high

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .speech: "Govor, majhna datoteka"
        case .standard: "Običajna"
        case .high: "Visoka"
        }
    }

    var bitRatePerChannel: Int {
        switch self {
        case .speech: 32_000
        case .standard: 64_000
        case .high: 128_000
        }
    }
}
