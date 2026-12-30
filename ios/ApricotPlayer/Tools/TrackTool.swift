import Foundation

enum TrackTool: String, CaseIterable, Identifiable, Hashable {
    case clip, effects, transcript, convert

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .clip: "Izreži odlomek"
        case .effects: "Obdelaj zvok"
        case .transcript: "Prepis in podnapisi"
        case .convert: "Pretvori v drug format"
        }
    }

    var symbol: String {
        switch self {
        case .clip: "scissors"
        case .effects: "slider.horizontal.3"
        case .transcript: "text.quote"
        case .convert: "arrow.triangle.2.circlepath"
        }
    }

    var needsLocalFile: Bool { self != .transcript }
}
