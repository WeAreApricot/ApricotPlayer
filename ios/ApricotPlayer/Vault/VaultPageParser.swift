import Foundation

/// Reads the tables, headings and login token of an AudioVault page.
/// Malformed HTML gives fewer records and never fails.
struct VaultPageParser {
    private let bytes: [UInt8]
    private var page = VaultPage()
    private var section = ""
    private var heading: String?
    private var row: [String]?
    private var cell: String?
    private var rowNumber: String?

    static func parse(_ html: String) -> VaultPage {
        var parser = VaultPageParser(html)
        parser.run()
        return parser.page
    }

    private init(_ html: String) {
        bytes = Array(html.utf8)
    }

    private mutating func run() {
        var index = 0
        while index < bytes.count {
            guard bytes[index] == UInt8(ascii: "<") else {
                let end = find("<", from: index) ?? bytes.count
                append(Self.unescape(text(index..<end)))
                index = end
                continue
            }
            if starts(with: "<!--", at: index) {
                index = find("-->", from: index + 4).map { $0 + 3 } ?? bytes.count
                continue
            }
            let isClosing = index + 1 < bytes.count && bytes[index + 1] == UInt8(ascii: "/")
            let nameStart = index + (isClosing ? 2 : 1)
            var nameEnd = nameStart
            while nameEnd < bytes.count, Self.isAlphanumeric(bytes[nameEnd]) { nameEnd += 1 }
            let end = tagEnd(from: nameEnd)
            guard nameEnd > nameStart else {
                if starts(with: "<!", at: index) || starts(with: "<?", at: index) {
                    index = end
                } else {
                    append("<")
                    index += 1
                }
                continue
            }
            let name = text(nameStart..<nameEnd).lowercased()
            index = end
            if isClosing {
                close(name)
            } else {
                open(name, attributes: attributes(in: nameEnd..<end))
                if name == "script" || name == "style" {
                    index = findClosingTag(name, from: end)
                }
            }
        }
    }

    // MARK: Elements

    private mutating func open(_ name: String, attributes: [String: String]) {
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            heading = ""
        case "tr":
            row = []
            rowNumber = nil
        case "td":
            if row != nil { cell = "" }
        case "a":
            guard let link = attributes["href"],
                  let url = URL(string: link, relativeTo: VaultAddress.base)?.absoluteURL,
                  VaultAddress.isTrusted(url) else { return }
            if row != nil, rowNumber == nil { rowNumber = Self.downloadNumber(url) }
            if attributes["rel"]?.lowercased() == "next" { page.nextPage = url }
        case "input":
            if attributes["name"] == "_token", page.token.isEmpty {
                page.token = attributes["value"] ?? ""
            }
            if attributes["name"] == "password" { page.hasPasswordField = true }
        default:
            break
        }
    }

    private mutating func close(_ name: String) {
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            guard let heading else { return }
            var value = Self.collapse(heading).lowercased()
            while value.hasSuffix(":") { value.removeLast() }
            section = value
            self.heading = nil
        case "td":
            guard let cell else { return }
            row?.append(Self.collapse(cell))
            self.cell = nil
        case "tr":
            if let row, let rowNumber {
                page.records.append(.init(section: section, cells: row, downloadNumber: rowNumber))
            }
            row = nil
            cell = nil
            rowNumber = nil
        default:
            break
        }
    }

    private mutating func append(_ text: String) {
        cell?.append(text)
        heading?.append(text)
    }

    private static func downloadNumber(_ url: URL) -> String? {
        let parts = url.pathComponents
        guard parts.count == 3, parts[1] == "download",
              parts[2].isEmpty == false, parts[2].utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return parts[2]
    }

    // MARK: Attributes

    private func attributes(in range: Range<Int>) -> [String: String] {
        var result: [String: String] = [:]
        var index = range.lowerBound
        let end = range.upperBound
        while index < end {
            guard Self.isNameByte(bytes[index]) else {
                index += 1
                continue
            }
            let nameStart = index
            while index < end, Self.isNameByte(bytes[index]) { index += 1 }
            let name = text(nameStart..<index).lowercased()
            skipSpace(&index, end)
            guard index < end, bytes[index] == UInt8(ascii: "=") else { continue }
            index += 1
            skipSpace(&index, end)
            guard index < end else { break }
            let value: Range<Int>
            if bytes[index] == UInt8(ascii: "\"") || bytes[index] == UInt8(ascii: "'") {
                let quote = bytes[index]
                let start = index + 1
                index = start
                while index < end, bytes[index] != quote { index += 1 }
                value = start..<index
                index += 1
            } else {
                let start = index
                while index < end, Self.isSpace(bytes[index]) == false, bytes[index] != UInt8(ascii: ">") { index += 1 }
                value = start..<index
            }
            if result[name] == nil { result[name] = Self.unescape(text(value)) }
        }
        return result
    }

    private func skipSpace(_ index: inout Int, _ end: Int) {
        while index < end, Self.isSpace(bytes[index]) { index += 1 }
    }

    // MARK: Scanning

    private func text(_ range: Range<Int>) -> String {
        String(decoding: bytes[range], as: UTF8.self)
    }

    private func starts(with pattern: StaticString, at index: Int) -> Bool {
        let length = pattern.utf8CodeUnitCount
        guard index + length <= bytes.count else { return false }
        return (0..<length).allSatisfy { bytes[index + $0] == pattern.utf8Start[$0] }
    }

    private func find(_ pattern: StaticString, from start: Int) -> Int? {
        var index = start
        while index < bytes.count {
            if starts(with: pattern, at: index) { return index }
            index += 1
        }
        return nil
    }

    private func findClosingTag(_ name: String, from start: Int) -> Int {
        var index = start
        let length = name.utf8.count
        while let found = find("</", from: index) {
            let nameEnd = min(found + 2 + length, bytes.count)
            if text((found + 2)..<nameEnd).lowercased() == name { return found }
            index = found + 2
        }
        return bytes.count
    }

    /// The index after the ">" that ends a tag, ignoring quoted text.
    private func tagEnd(from start: Int) -> Int {
        var quote: UInt8?
        var index = start
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                quote = byte
            } else if byte == UInt8(ascii: ">") {
                return index
            }
        }
        return bytes.count
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 32 || (9...13).contains(byte)
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }

    private static func isNameByte(_ byte: UInt8) -> Bool {
        isAlphanumeric(byte) || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "_") || byte == UInt8(ascii: ":")
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let entities = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{a0}",
        "laquo": "«", "raquo": "»", "ndash": "–", "mdash": "—", "hellip": "…",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”"
    ]

    private static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacing(/&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});/) { match in
            let name = match.output.1
            guard name.hasPrefix("#") else { return entities[String(name)] ?? String(match.output.0) }
            let digits = name.dropFirst()
            let value = digits.first?.lowercased() == "x"
                ? UInt32(digits.dropFirst(), radix: 16)
                : UInt32(digits)
            return value.flatMap(Unicode.Scalar.init).map(String.init) ?? String(match.output.0)
        }
    }
}
