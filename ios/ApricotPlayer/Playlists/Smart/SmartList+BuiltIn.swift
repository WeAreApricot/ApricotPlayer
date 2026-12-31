import Foundation

extension SmartList {
    /// Lists that are always there. Their ids are fixed, so rows stay the same.
    static let builtIn: [SmartList] = [
        SmartList(id: fixedID(1), name: String(localized: "Najbolj poslušano"),
                  rules: [SmartRule(id: fixedID(11), field: .playCount, comparison: .atLeast, number: 1)]),
        SmartList(id: fixedID(2), name: String(localized: "Nedokončano"),
                  rules: [SmartRule(id: fixedID(21), field: .started, comparison: .yes)] + recorded(22),
                  order: .recentlyPlayed, limit: nil),
        SmartList(id: fixedID(3), name: String(localized: "Še neposlušano"),
                  rules: [SmartRule(id: fixedID(31), field: .playCount, comparison: .atMost, number: 0)] + recorded(32),
                  order: .library, limit: nil),
        SmartList(id: fixedID(4), name: String(localized: "Priljubljeno, a redko poslušano"),
                  rules: [SmartRule(id: fixedID(41), field: .favorite, comparison: .yes)], order: .leastPlayed),
        SmartList(id: fixedID(5), name: String(localized: "Preneseno na napravo"),
                  rules: [SmartRule(id: fixedID(51), field: .downloaded, comparison: .yes)], order: .library, limit: nil),
        SmartList(id: fixedID(7), name: String(localized: "Najbolj poslušano ta mesec"),
                  rules: [SmartRule(id: fixedID(71), field: .monthCount, comparison: .atLeast, number: 1)], order: .thisMonth),
        SmartList(id: fixedID(8), name: String(localized: "Že mesec dni neposlušano"),
                  rules: [SmartRule(id: fixedID(81), field: .daysSince, comparison: .atLeast, number: 30)], order: .leastPlayed),
        SmartList(id: fixedID(10), name: String(localized: "Preneseno zadnjih 7 dni"),
                  rules: [SmartRule(id: fixedID(101), field: .downloadDays, comparison: .atMost, number: 7)],
                  order: .recentlyDownloaded, limit: nil),
        SmartList(id: fixedID(12), name: String(localized: "Neposlušane epizode"),
                  rules: [SmartRule(id: fixedID(121), field: .episodePlayed, comparison: .no)], order: .library, limit: 200),
        SmartList(id: fixedID(9), name: String(localized: "Tempo od 120 do 130 BPM"),
                  rules: [SmartRule(id: fixedID(91), field: .tempo, comparison: .between, number: 120, upper: 130)],
                  order: .slowest, limit: nil),
        SmartList(id: fixedID(6), name: String(localized: "Presenečenje"),
                  rules: [SmartRule(id: fixedID(61), field: .playCount, comparison: .atMost, number: 0)] + recorded(62),
                  order: .random),
    ]

    var isBuiltIn: Bool { Self.builtIn.contains { $0.id == id } }

    /// Live streams never end, so they are neither unfinished nor waiting.
    private static func recorded(_ number: UInt8) -> [SmartRule] {
        [SmartRule(id: fixedID(number), field: .kind, comparison: .no, kind: .radio),
         SmartRule(id: fixedID(number + 1), field: .kind, comparison: .no, kind: .iptv)]
    }

    private static func fixedID(_ number: UInt8) -> UUID {
        UUID(uuid: (0xA9, 0x81, 0xC0, 0x70, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number))
    }
}
