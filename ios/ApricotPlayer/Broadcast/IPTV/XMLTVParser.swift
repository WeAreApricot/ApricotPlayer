import Foundation

/// Reads the programmes of the wanted channels around now, so a guide for
/// thousands of channels does not fill the memory.
final class XMLTVParser: NSObject, XMLParserDelegate {
    static let maximumSize = 96 * 1024 * 1024

    private struct Entry {
        var title = ""
        var details = ""
        var start: Date
        var end: Date?
    }

    private let wanted: Set<String>
    private let window: Range<Date>
    private var entries: [String: [Entry]] = [:]
    private var channel = ""
    private var entry: Entry?
    private var text = ""
    private var element = ""
    private var isXMLTV = false

    private init(wanted: Set<String>, window: Range<Date>) {
        self.wanted = wanted
        self.window = window
    }

    static func parse(_ data: Data, wanted: Set<String>, around now: Date = .now) throws -> ProgrammeGuide {
        let xml = Gunzip.isPacked(data) ? try Gunzip.unpack(data, limit: maximumSize) : data
        guard xml.count <= maximumSize else { throw IPTVError.guideTooLarge }
        let reader = XMLTVParser(wanted: wanted, window: now.addingTimeInterval(-12 * 3600)..<now.addingTimeInterval(48 * 3600))
        let parser = XMLParser(data: xml)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let isComplete = parser.parse()
        try Task.checkCancellation()
        guard isComplete, reader.isXMLTV else { throw IPTVError.guideInvalid }
        return reader.guide
    }

    private var guide: ProgrammeGuide {
        ProgrammeGuide(programmes: entries.compactMapValues { entries in
            let sorted = entries.sorted { $0.start < $1.start }
            var starts = Set<Date>()
            let programmes = sorted.enumerated().compactMap { index, entry -> Programme? in
                // Without its own end a programme lasts until the next one.
                let following = index + 1 < sorted.count ? sorted[index + 1].start : nil
                guard let end = entry.end ?? following, end > entry.start, starts.insert(entry.start).inserted else { return nil }
                return Programme(title: entry.title, details: entry.details, start: entry.start, end: end)
            }
            return programmes.isEmpty ? nil : programmes
        })
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        if name == "tv" { isXMLTV = true }
        element = name
        text = ""
        guard name == "programme" else { return }
        if Task.isCancelled { parser.abortParsing() }
        entry = nil
        channel = attributes["channel"] ?? ""
        guard wanted.contains(channel), let start = attributes["start"].flatMap(Self.date), start < window.upperBound else { return }
        let end = attributes["stop"].flatMap(Self.date)
        guard (end ?? start.addingTimeInterval(6 * 3600)) > window.lowerBound else { return }
        entry = Entry(start: start, end: end)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if entry != nil, element == "title" || element == "desc" { text += string }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if entry != nil, element == "title" || element == "desc" { text += String(decoding: data, as: UTF8.self) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        element = ""
        switch name {
        // The first language is the channel's own.
        case "title": if entry?.title.isEmpty == true { entry?.title = text.trimmed }
        case "desc": if entry?.details.isEmpty == true { entry?.details = text.trimmed }
        case "programme":
            if let entry { entries[channel, default: []].append(entry) }
            entry = nil
        default: break
        }
    }

    /// `20261113090000 +0100`; seconds may be missing, and so may the zone,
    /// which then means UTC.
    static func date(_ value: String) -> Date? {
        let parts = value.split(separator: " ")
        guard let digits = parts.first, digits.count >= 12, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let numbers = digits.utf8.map { Int($0) - 48 }
        func number(_ start: Int, _ count: Int) -> Int { numbers[start..<(start + count)].reduce(0) { $0 * 10 + $1 } }
        let (year, month, day) = (number(0, 4), number(4, 2), number(6, 2))
        let (hour, minute, second) = (number(8, 2), number(10, 2), numbers.count >= 14 ? number(12, 2) : 0)
        guard year > 1900, (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 61 else { return nil }
        var offset = 0
        if parts.count > 1 {
            let zone = parts[1].utf8.filter { $0 != UInt8(ascii: ":") }
            let zoneDigits = zone.dropFirst().map { Int($0) - 48 }
            if zone.count == 5, let sign = zone.first, sign == UInt8(ascii: "+") || sign == UInt8(ascii: "-"), zoneDigits.allSatisfy({ (0...9).contains($0) }) {
                offset = (zoneDigits[0] * 10 + zoneDigits[1]) * 3600 + (zoneDigits[2] * 10 + zoneDigits[3]) * 60
                if sign == UInt8(ascii: "-") { offset = -offset }
            }
        }
        // Days since 1970 in the Gregorian calendar, with the year from March.
        // Date formatters are far too slow for a guide with 100,000 rows.
        let shifted = month <= 2 ? year - 1 : year
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let days = shifted * 365 + shifted / 4 - shifted / 100 + shifted / 400 + dayOfYear - 719_468
        return Date(timeIntervalSince1970: Double(days * 86400 + hour * 3600 + minute * 60 + second - offset))
    }
}
