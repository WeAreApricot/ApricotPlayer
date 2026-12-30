/// Gives every channel the same access, whether the system interleaves them or not. The memory belongs to the renderer.
struct SoundChannels {
    let samples: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    let strides: UnsafeMutablePointer<Int>
    let count: Int

    subscript(channel: Int, frame: Int) -> Float {
        get { samples[channel][frame * strides[channel]] }
        nonmutating set { samples[channel][frame * strides[channel]] = newValue }
    }
}
