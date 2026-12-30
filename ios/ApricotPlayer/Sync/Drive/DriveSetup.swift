import Foundation

/// What Google Drive holds when a device connects.
enum DriveCloud: Sendable, Equatable { case empty, plain, encrypted }

struct DriveSetup: Sendable {
    var name: String
    /// The password for new data, or either secret for existing data.
    var secret: String?
}
