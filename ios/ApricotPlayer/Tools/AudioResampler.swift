import AVFoundation

/// Changes the sample rate of a stream of buffers. Pass nil at the end to receive the remaining audio.
final class AudioResampler {
    /// The converter asks for input inside `convert`, on the same thread, so nothing is shared between threads.
    private final class Input: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        var hasEnded = false
    }

    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer

    /// - Parameter mixesChannels: Without it a smaller number of channels keeps only the first ones.
    init(from source: AVAudioFormat, to target: AVAudioFormat, mixesChannels: Bool = false) throws {
        guard let converter = AVAudioConverter(from: source, to: target),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 8_192)
        else { throw AudioToolError.renderFailed }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        converter.downmix = mixesChannels
        self.converter = converter
        self.output = output
    }

    func convert(_ buffer: AVAudioPCMBuffer?, write: (AVAudioPCMBuffer) throws -> Void) throws {
        let input = Input()
        input.buffer = buffer
        input.hasEnded = buffer == nil
        while true {
            var failure: NSError?
            let status = converter.convert(to: output, error: &failure) { _, status in
                if let next = input.buffer {
                    input.buffer = nil
                    status.pointee = .haveData
                    return next
                }
                status.pointee = input.hasEnded ? .endOfStream : .noDataNow
                return nil
            }
            if status == .error { throw failure ?? AudioToolError.renderFailed }
            if output.frameLength > 0 { try write(output) }
            if status != .haveData { return }
        }
    }
}
