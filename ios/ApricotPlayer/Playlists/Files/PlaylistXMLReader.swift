import Foundation

/// Reads XSPF and ASX. Tag and attribute names are compared without case,
/// because ASX files write them in every way.
final class PlaylistXMLReader: NSObject, XMLParserDelegate {
    private let entryTag: String
    private var file = PlaylistFile()
    private var entry: PlaylistFileEntry?
    private var path: [String] = []
    private var text = ""

    private init(entryTag: String) {
        self.entryTag = entryTag
    }

    static func read(_ data: Data, entryTag: String) throws -> PlaylistFile {
        let reader = PlaylistXMLReader(entryTag: entryTag)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        guard parser.parse() else { throw PlaylistFileError.unreadable }
        return reader.file
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        let name = elementName.lowercased()
        path.append(name)
        text = ""
        if name == entryTag {
            entry = PlaylistFileEntry(location: "", isReference: true)
        } else if name == "ref", entry?.location.isEmpty == true {
            entry?.location = attributes.first { $0.key.lowercased() == "href" }?.value ?? ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let name = path.popLast() ?? ""
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        if name == entryTag {
            if let entry, !entry.location.isEmpty { file.entries.append(entry) }
            entry = nil
        } else if path.last == entryTag {
            switch name {
            case "location" where entry?.location.isEmpty == true: entry?.location = value
            case "title": entry?.title = value
            case "creator", "author": entry?.subtitle = value
            // XSPF counts milliseconds; ASX writes a clock time in an attribute.
            case "duration": entry?.duration = Double(value).flatMap { $0.isFinite && $0 > 0 ? $0 / 1000 : nil }
            case "image": entry?.artwork = URL(string: value).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
            default: break
            }
        } else if name == "title", path.count == 1 {
            file.title = value
        }
    }
}
