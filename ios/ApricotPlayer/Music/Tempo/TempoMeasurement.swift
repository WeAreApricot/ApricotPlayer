import Foundation

/// What one file says about its tempo.
struct TempoMeasurement: Equatable, Sendable {
    /// One value for each measured section, `nil` where no beat was clear.
    var sections: [Double?] = [nil, nil, nil]
    /// The tempo from the tag.
    var named: Double?
    /// A replaced file has another date and is measured again.
    var fileDate: Date?
}
