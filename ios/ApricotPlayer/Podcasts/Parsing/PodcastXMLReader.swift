import Foundation

/// Builds a bounded tree and refuses entity declarations and external resources.
final class PodcastXMLReader: NSObject, XMLParserDelegate {
    private static let maximumNodes = 300_000
    private static let maximumDepth = 100

    private var root: PodcastXMLNode?
    private var stack: [PodcastXMLNode] = []
    private var nodeCount = 0

    static func read(_ data: Data) throws -> PodcastXMLNode {
        // Some publishers put blank lines before the XML declaration.
        let whitespace: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        let content = Data(data.drop { whitespace.contains($0) })
        let reader = PodcastXMLReader()
        let parser = XMLParser(data: content)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), let root = reader.root else { throw PodcastError.invalidXML }
        return root
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        nodeCount += 1
        guard nodeCount <= Self.maximumNodes, stack.count < Self.maximumDepth else {
            parser.abortParsing()
            return
        }
        let node = PodcastXMLNode(qualifiedName: elementName, attributes: attributes)
        if let parent = stack.last { parent.parts.append(.node(node)) } else { root = node }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.parts.append(.text(string))
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        stack.last?.parts.append(.text(String(decoding: block, as: UTF8.self)))
    }

    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        parser.abortParsing()
    }
}
