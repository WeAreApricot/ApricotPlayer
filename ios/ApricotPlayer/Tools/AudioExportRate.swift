import Foundation

enum AudioExportRate: Double, CaseIterable, Identifiable, Sendable {
    case source = 0
    case cd = 44_100
    case studio = 48_000

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .source: "Kot v izvirniku"
        case .cd: "44,1 kHz"
        case .studio: "48 kHz"
        }
    }
}
