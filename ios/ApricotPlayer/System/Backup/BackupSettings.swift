import Foundation

/// Settings that belong into a backup. Only known keys are read and written, so a file can never change anything else.
struct BackupSettings: Codable, Equatable, Sendable {
    enum Value: Codable, Equatable, Sendable {
        case flag(Bool)
        case number(Double)
        case text(String)
        /// A group of settings that its own type reads and checks.
        case group(Data)
    }

    private enum Kind { case flag, number, text, group }

    private static let known: [String: Kind] = [
        "pinned": .text, HomeSection.orderKey: .text, "saveHistory": .flag, "files.order": .text, Announcer.shortKey: .flag,
        "playback.preferences": .group, "playback.sound": .group, "playback.quickPositions": .group,
        "tools.subtitleSpeechRate": .number, "preview.seconds": .number, "lyrics.readsLines": .flag,
        "downloads.automaticLimit": .number, "notices.downloads": .flag, "later.removesFinished": .flag,
    ]

    private(set) var values: [String: Value] = [:]

    init() {}

    init(from defaults: UserDefaults) {
        for (key, kind) in Self.known {
            guard let object = defaults.object(forKey: key) else { continue }
            switch kind {
            case .flag: values[key] = .flag(defaults.bool(forKey: key))
            case .number: values[key] = .number(defaults.double(forKey: key))
            case .text: values[key] = (object as? String).map(Value.text)
            case .group: values[key] = (object as? Data).map(Value.group)
            }
        }
    }

    /// A setting that is missing in the backup returns to its default.
    func write(to defaults: UserDefaults) {
        for (key, kind) in Self.known {
            switch (kind, values[key]) {
            case (.flag, .flag(let value)): defaults.set(value, forKey: key)
            case (.number, .number(let value)) where value.isFinite: defaults.set(value, forKey: key)
            case (.text, .text(let value)): defaults.set(value, forKey: key)
            case (.group, .group(let value)): defaults.set(value, forKey: key)
            default: defaults.removeObject(forKey: key)
            }
        }
    }
}
