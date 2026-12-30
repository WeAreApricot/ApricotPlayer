import Foundation

/// A download that is waiting, running or failed.
struct VaultJob: Identifiable, Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case waiting
        case downloading(received: Int64, expected: Int64)
        case unpacking(Double)
        case failed(VaultError)
    }

    let title: VaultTitle
    var phase: Phase = .waiting

    var id: VaultTitle.ID { title.id }

    var isFailed: Bool {
        if case .failed = phase { true } else { false }
    }
}
