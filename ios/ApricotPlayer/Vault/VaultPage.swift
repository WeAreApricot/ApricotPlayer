import Foundation

/// The parts of an AudioVault page that the app uses.
struct VaultPage: Equatable, Sendable {
    struct Record: Equatable, Sendable {
        var section: String
        var cells: [String]
        var downloadNumber: String
    }

    var token = ""
    var hasPasswordField = false
    var records: [Record] = []
    var nextPage: URL?

    func titles(in category: VaultCategory, section: String? = nil) -> [VaultTitle] {
        var seen = Set<String>()
        return records.compactMap { record in
            guard section == nil || record.section == section,
                  record.cells.count >= 2,
                  record.cells[1].isEmpty == false,
                  seen.insert(record.downloadNumber).inserted else { return nil }
            return VaultTitle(number: record.downloadNumber, name: record.cells[1], category: category)
        }
    }
}
