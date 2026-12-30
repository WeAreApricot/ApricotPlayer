import Synchronization

/// Carries settings to the audio thread without locks. The main actor writes, any number of taps read.
///
/// A reader may briefly see a mix of old and new values. Every value is valid on its own,
/// and the revision that follows makes the reader load the complete set.
final class SoundParameters: Sendable {
    static let bandCount = 15

    private let bands = InlineArray<15, Atomic<UInt32>> { _ in Atomic(0) }
    private let levelBits = Atomic<UInt32>(Float(1).bitPattern)
    private let boostBits: Atomic<UInt32>
    private let revisionCount = Atomic<Int>(0)

    init(boost: Float) {
        boostBits = Atomic(boost.bitPattern)
    }

    var revision: Int { revisionCount.load(ordering: .acquiring) }

    /// Linear gain for speech.
    var boost: Float {
        get { Float(bitPattern: boostBits.load(ordering: .relaxed)) }
        set {
            boostBits.store(newValue.bitPattern, ordering: .relaxed)
            revisionCount.wrappingAdd(1, ordering: .releasing)
        }
    }

    /// Linear gain from ReplayGain and the equalizer's headroom.
    var level: Float { Float(bitPattern: levelBits.load(ordering: .relaxed)) }

    func gain(ofBand index: Int) -> Float {
        Float(bitPattern: bands[index].load(ordering: .relaxed))
    }

    func set(gains: [Double], level: Double) {
        for index in 0..<min(gains.count, Self.bandCount) {
            bands[index].store(Float(gains[index]).bitPattern, ordering: .relaxed)
        }
        levelBits.store(Float(level).bitPattern, ordering: .relaxed)
        revisionCount.wrappingAdd(1, ordering: .releasing)
    }
}
