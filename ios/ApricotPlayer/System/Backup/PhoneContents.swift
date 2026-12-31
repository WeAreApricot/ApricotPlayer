import Foundation

/// Everything a phone backup can hold.
struct PhoneContents: Codable, Sendable {
    var library = Library.Snapshot()
    var podcasts = PodcastLibrary()
    var radio = RadioLibrary()
    var smartLists: [SmartList] = []
    var settings = BackupSettings()
}
