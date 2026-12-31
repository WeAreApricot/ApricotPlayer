import Foundation

/// A download that is waiting, running, paused or failed.
struct VaultJob: Identifiable, Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case waiting
        case downloading(received: Int64, expected: Int64)
        case unpacking(Double)
        /// Zero received bytes mean that the next start begins again.
        case paused(received: Int64, expected: Int64)
        case failed(VaultError)
    }

    let title: VaultTitle
    var phase: Phase = .waiting

    var id: VaultTitle.ID { title.id }

    /// Failed or paused, so the listener can start it again.
    var isStopped: Bool {
        switch phase {
        case .failed, .paused: true
        case .waiting, .downloading, .unpacking: false
        }
    }
}
