import Foundation

/// Turns episode notes into readable text without loading any web content.
enum PodcastHTML {
    static func plainText(_ html: String) -> String {
        let hasTags = containsTag(html)
        guard hasTags || html.contains("&") else { return tidy(html) }
        guard hasTags else { return tidy(decodeEntities(html)) }

        var output = ""
        var rest = html[...]
        var link: (address: String, start: Int)?
        while let open = rest.utf8.firstIndex(of: UInt8(ascii: "<")) {
            output += flatten(rest[..<open])
            let after = rest.utf8.index(after: open)
            guard after < rest.endIndex, rest[after].isLetter || rest[after] == "/" || rest[after] == "!" else {
                output += "<"
                rest = rest[after...]
                continue
            }
            if rest[open...].hasPrefix("<!--") {
                rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? rest[rest.endIndex...]
                continue
            }
            guard let close = rest[after...].utf8.firstIndex(of: UInt8(ascii: ">")) else {
                rest = rest[rest.endIndex...]
                break
            }
            let tag = rest[after..<close]
            rest = rest[rest.utf8.index(after: close)...]
            let name = tag.prefix { $0.isLetter || $0.isNumber || $0 == "/" }.lowercased()
            switch name {
            case "script", "style":
                rest = rest.range(of: "</\(name)", options: .caseInsensitive).map { rest[$0.lowerBound...] } ?? rest[rest.endIndex...]
            case "br", "br/", "div", "/div", "tr", "/ul", "/ol", "/li": output += "\n"
            case "p", "/p", "/h1", "/h2", "/h3", "/h4", "h1", "h2", "h3", "h4": output += "\n\n"
            case "li": output += "\n• "
            case "a":
                link = address(in: tag).map { ($0, output.utf8.count) }
            case "/a":
                if let link, let url = PodcastURL.remote(decodeEntities(link.address)) {
                    let label = String(decoding: output.utf8.dropFirst(link.start), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !label.contains(url.host() ?? "") { output += " (\(url.absoluteString))" }
                }
                link = nil
            default: break
            }
        }
        output += flatten(rest)
        return tidy(decodeEntities(output))
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "&")) else { return text }
        var output = ""
        var rest = text[...]
        while let start = rest.utf8.firstIndex(of: UInt8(ascii: "&")) {
            output += rest[..<start]
            let name = rest[rest.utf8.index(after: start)...]
            // The longest known name has six letters; numeric references stay below ten characters.
            if let end = name.utf8.prefix(10).firstIndex(of: UInt8(ascii: ";")), let value = entity(name[..<end]) {
                output += value
                rest = rest[rest.utf8.index(after: end)...]
            } else {
                output += "&"
                rest = name
            }
        }
        return output + rest
    }

    private static func entity(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return entities[String(name)] }
        let digits = name.dropFirst()
        let isHex = digits.hasPrefix("x") || digits.hasPrefix("X")
        let value = isHex ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }

    /// Plain notes may contain "<" as a sign, so only a complete tag counts.
    private static func containsTag(_ text: String) -> Bool {
        var rest = text.utf8[...]
        while let open = rest.firstIndex(of: UInt8(ascii: "<")) {
            rest = rest[rest.index(after: open)...]
            guard let next = rest.first, next == UInt8(ascii: "/") || next == UInt8(ascii: "!")
                    || Character(Unicode.Scalar(next)).isLetter else { continue }
            if rest.contains(UInt8(ascii: ">")) { return true }
        }
        return false
    }

    /// Notes with tappable addresses, also available through the VoiceOver link rotor.
    static func linked(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let range = Range(match.range, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result) else { continue }
            result[lower..<upper].link = url
        }
        return result
    }

    private static func address(in tag: Substring) -> String? {
        guard let name = tag.range(of: "href", options: .caseInsensitive) else { return nil }
        let value = tag[name.upperBound...].drop { $0.isWhitespace || $0 == "=" }
        guard let quote = value.first, quote == "\"" || quote == "'" else { return nil }
        return String(value.dropFirst().prefix { $0 != quote })
    }

    /// Line breaks in HTML source are ordinary spaces.
    private static func flatten(_ text: Substring) -> String {
        String(decoding: text.utf8.map { $0 == 0x0A || $0 == 0x0D ? 0x20 : $0 }, as: UTF8.self)
    }

    /// Collapses spaces and blank lines. Works on bytes, because archives hold thousands of long notes.
    private static func tidy(_ text: String) -> String {
        var output: [UInt8] = []
        output.reserveCapacity(text.utf8.count)
        var lineBreaks = 0
        var needsSpace = false
        // A no-break space is two bytes and reads like an ordinary space.
        for byte in text.replacing("\u{A0}", with: " ").utf8 {
            switch byte {
            case 0x0A:
                lineBreaks += 1
                needsSpace = false
            case 0x20, 0x09, 0x0B, 0x0C, 0x0D:
                needsSpace = true
            default:
                if !output.isEmpty {
                    if lineBreaks > 0 {
                        output.append(contentsOf: repeatElement(0x0A, count: min(lineBreaks, 2)))
                    } else if needsSpace {
                        output.append(0x20)
                    }
                }
                lineBreaks = 0
                needsSpace = false
                output.append(byte)
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    private static let entities = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—",
        "hellip": "…", "bull": "•", "laquo": "«", "raquo": "»", "lsquo": "‘", "rsquo": "’", "ldquo": "“",
        "rdquo": "”", "bdquo": "„", "sbquo": "‚", "copy": "©", "reg": "®", "trade": "™", "euro": "€", "deg": "°",
        "scaron": "š", "Scaron": "Š", "zcaron": "ž", "Zcaron": "Ž", "ccaron": "č", "Ccaron": "Č", "eacute": "é",
        "agrave": "à", "egrave": "è", "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß",
    ]
}
