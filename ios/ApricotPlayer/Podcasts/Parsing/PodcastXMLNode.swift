import Foundation

/// Small XML tree. Names are lowercased and split from their namespace prefix.
final class PodcastXMLNode {
    enum Part {
        case text(String)
        case node(PodcastXMLNode)
    }

    let prefix: String
    let name: String
    let attributes: [String: String]
    var parts: [Part] = []

    init(qualifiedName: String, attributes: [String: String]) {
        let pieces = qualifiedName.lowercased().split(separator: ":", maxSplits: 1)
        prefix = pieces.count == 2 ? String(pieces[0]) : ""
        name = String(pieces.last ?? "")
        self.attributes = Dictionary(attributes.map { ($0.key.lowercased(), $0.value) }) { first, _ in first }
    }

    var children: [PodcastXMLNode] {
        parts.compactMap { if case .node(let node) = $0 { node } else { nil } }
    }

    var text: String { rawText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var rawText: String {
        parts.map { part in
            switch part {
            case .text(let text): text
            case .node(let node): node.rawText
            }
        }.joined()
    }

    func children(_ name: String) -> [PodcastXMLNode] { children.filter { $0.name == name } }

    /// First non-empty text for the names in order; an element without a prefix wins.
    func childText(_ names: String...) -> String {
        for name in names {
            let matches = children(name)
            let ordered = matches.filter { $0.prefix.isEmpty } + matches.filter { !$0.prefix.isEmpty }
            if let text = ordered.lazy.map(\.text).first(where: { !$0.isEmpty }) { return text }
        }
        return ""
    }
}
