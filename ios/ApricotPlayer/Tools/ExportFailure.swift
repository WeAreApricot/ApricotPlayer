import Foundation

struct ExportFailure: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
}
