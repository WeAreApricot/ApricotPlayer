import Foundation

/// Every typed word must be somewhere in the item, in any order, without regard to case and accents.
struct SearchTerms: Sendable {
    let words: [String]

    init(_ text: String) {
        words = text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    func match(_ fields: String...) -> Bool {
        !words.isEmpty && words.allSatisfy { word in fields.contains { Self.contains($0, word) } }
    }

    /// The best results have every word in their name.
    func ranked<Item>(_ items: [Item], name: (Item) -> String) -> [Item] {
        var first: [Item] = [], rest: [Item] = []
        for item in items {
            if match(name(item)) { first.append(item) } else { rest.append(item) }
        }
        return first + rest
    }

    private static func contains(_ text: String, _ word: String) -> Bool {
        text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
