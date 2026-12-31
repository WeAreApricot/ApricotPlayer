import Foundation

/// Chapters named by the feed: Podlove Simple Chapters inside it, or a linked Podcasting 2.0 file.
/// Both are kept under the names of the desktop archive.
enum PodcastChapters {
    static let maximumBytes = 1_000_000

    static func extra(of item: PodcastXMLNode, base: URL) -> [String: PodcastJSONValue] {
        var extra: [String: PodcastJSONValue] = [:]
        let containers = item.children("chapters")
        let address = containers.lazy
            .compactMap { PodcastURL.remote($0.attributes["url"] ?? $0.attributes["href"], relativeTo: base) }.first
        if let address { extra["chapters_url"] = .string(address.absoluteString) }
        let rows = containers.flatMap { $0.children("chapter") }.compactMap { node -> PodcastJSONValue? in
            guard let start = seconds(node.attributes["start"] ?? node.attributes["time"] ?? node.childText("start")) else { return nil }
            var row: [String: PodcastJSONValue] = ["start_time": .double(start)]
            row["title"] = .string(node.attributes["title"] ?? node.childText("title"))
            if let end = seconds(node.attributes["end"] ?? node.childText("end")), end > start { row["end_time"] = .double(end) }
            return .object(row)
        }
        if !rows.isEmpty { extra["chapters"] = .array(rows) }
        return extra
    }

    static func inline(_ episode: PodcastEpisode) -> [Chapter] {
        guard case .array(let rows) = episode.extra["chapters"] else { return [] }
        return chapters(rows, duration: episode.duration)
    }

    static func address(_ episode: PodcastEpisode) -> URL? { PodcastURL.remote(episode.extra["chapters_url"]?.string) }

    static func parse(_ data: Data, duration: Double?) throws -> [Chapter] {
        guard let document = try? JSONDecoder().decode(PodcastJSONValue.self, from: data) else { throw PodcastError.invalidChapters }
        switch document {
        case .array(let rows): return chapters(rows, duration: duration)
        case .object(let object):
            for key in ["chapters", "items"] {
                if case .array(let rows) = object[key], !rows.isEmpty { return chapters(rows, duration: duration) }
            }
            return []
        default: throw PodcastError.invalidChapters
        }
    }

    private static func chapters(_ rows: [PodcastJSONValue], duration: Double?) -> [Chapter] {
        let found = rows.compactMap { row -> (title: String, start: Double, end: Double?)? in
            // Chapters outside the table of contents only change a picture.
            guard case .object(let object) = row, object["toc"]?.bool != false,
                  let start = time(object["startTime"] ?? object["start_time"] ?? object["start"]) else { return nil }
            let title = (object["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (title, start, time(object["endTime"] ?? object["end_time"] ?? object["end"]))
        }.sorted { $0.start < $1.start }
        return found.enumerated().map { index, chapter in
            let next = index + 1 < found.count ? found[index + 1].start : duration ?? .infinity
            let end = chapter.end.flatMap { $0 > chapter.start ? $0 : nil } ?? max(next, chapter.start)
            let number = index + 1
            return Chapter(id: number, title: chapter.title.isEmpty ? String(localized: "Poglavje \(number)") : chapter.title,
                           start: chapter.start, end: end)
        }
    }

    private static func time(_ value: PodcastJSONValue?) -> Double? {
        value?.number.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? value?.string.flatMap(seconds)
    }

    /// Unlike a duration, a chapter may start at zero.
    private static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).replacing(",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value.isFinite, value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total
    }
}
