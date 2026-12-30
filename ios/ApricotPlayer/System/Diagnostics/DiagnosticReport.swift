import SwiftUI
import UIKit

/// Facts that help to find a problem. It holds no titles, addresses, names or identifiers of the listener's content.
struct DiagnosticReport {
    struct Row: Identifiable {
        let id = UUID()
        let name: String
        let value: String
    }

    struct Section: Identifiable {
        let id = UUID()
        let title: String
        var rows: [Row]
    }

    let sections: [Section]

    var text: String {
        sections.map { section in
            ([section.title] + section.rows.map { "\($0.name): \($0.value)" }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

extension DiagnosticReport {
    @MainActor
    init(session: AppSession, downloads: Downloads, log: ErrorLog = .shared) async {
        let player = session.player
        let library = session.library
        let podcasts = PodcastStore.shared
        await podcasts.load()
        let device = UIDevice.current
        func answer(_ value: Bool) -> String { value ? String(localized: "da") : String(localized: "ne") }
        func number(_ value: Int) -> String { value.formatted() }

        var sections = [
            Section(title: String(localized: "Aplikacija in naprava"), rows: [
                Row(name: "ApricotPlayer", value: "\(AppVersion.current) (\(AppVersion.build))"),
                Row(name: "iOS", value: device.systemVersion),
                Row(name: String(localized: "Model"), value: Self.model),
                Row(name: String(localized: "Jezik"), value: Locale.current.identifier),
            ]),
            Section(title: String(localized: "Dostopnost"), rows: [
                Row(name: "VoiceOver", value: answer(UIAccessibility.isVoiceOverRunning)),
                Row(name: String(localized: "Velikost besedila"), value: UIApplication.shared.preferredContentSizeCategory.rawValue
                    .replacing("UICTContentSizeCategory", with: "")),
                Row(name: String(localized: "Manj gibanja"), value: answer(UIAccessibility.isReduceMotionEnabled)),
                Row(name: String(localized: "Kratka obvestila"), value: answer(Announcer.isShort)),
            ]),
            Section(title: String(localized: "Število"), rows: [
                Row(name: String(localized: "Datoteke in povezave"), value: number(library.tracks.count)),
                Row(name: String(localized: "Zaznamki"), value: number(library.bookmarks.count)),
                Row(name: String(localized: "Seznami predvajanja"), value: number(library.playlists.count)),
                Row(name: String(localized: "Čakalna vrsta"), value: number(player.queue.entries.count)),
                Row(name: String(localized: "Podkasti"), value: number(podcasts.feeds.count)),
                Row(name: String(localized: "Podkasti z napako pri osvežitvi"), value: number(podcasts.feeds.count { !$0.lastError.isEmpty })),
                Row(name: String(localized: "Viri IPTV"), value: number(IPTVStore.shared.sources.count)),
                Row(name: String(localized: "Prenosi"), value: number(downloads.records.count)),
            ]),
            Section(title: String(localized: "Prostor"), rows: [
                Row(name: String(localized: "Prenosi zasedajo"), value: downloads.usedCapacity.formatted(.byteCount(style: .file))),
                Row(name: String(localized: "Prosto na iPhonu"), value: downloads.availableCapacity?.formatted(.byteCount(style: .file)) ?? "?"),
            ]),
            Section(title: String(localized: "Nastavitve predvajanja"), rows: Self.rows(of: player.preferences) + Self.rows(of: player.sound.value)),
        ]
        let failures = Dictionary(grouping: downloads.records.compactMap { record -> String? in
            guard case .failed(let failure) = record.state else { return nil }
            return failure.rawValue
        }, by: \.self)
        if !failures.isEmpty {
            sections.append(Section(title: String(localized: "Neuspeli prenosi"), rows: failures.keys.sorted().map {
                Row(name: $0, value: number(failures[$0]?.count ?? 0))
            }))
        }
        let errors = log.entries.suffix(30).reversed().map { entry in
            Row(name: "\(entry.date.formatted(date: .numeric, time: .standard)), \(entry.area.rawValue)", value: entry.code)
        }
        sections.append(Section(title: String(localized: "Zadnje napake"),
                                rows: errors.isEmpty ? [Row(name: String(localized: "Zapisane napake"), value: number(0))] : errors))
        self.sections = sections
    }

    /// Only switches, numbers and names of choices. Longer texts are never settings, so they are left out.
    private static func rows(of settings: some Encodable) -> [Row] {
        guard let data = try? JSONEncoder().encode(settings),
              let values = try? JSONDecoder().decode([String: PodcastJSONValue].self, from: data) else { return [] }
        return values.sorted { $0.key < $1.key }.compactMap { key, value in
            switch value {
            case .bool(let value): Row(name: key, value: String(value))
            case .int(let value): Row(name: key, value: String(value))
            case .double(let value): Row(name: key, value: String(value))
            case .string(let value) where value.count <= 24 && value.allSatisfy(\.isLetter): Row(name: key, value: value)
            default: nil
            }
        }
    }

    /// Such as iPhone17,1.
    private static var model: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
