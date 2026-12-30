import AVFoundation
import Speech

/// Reads a recording in the format the recognizer wants, one second at a time, so a long file never sits in memory.
struct SpeechAudio: AsyncSequence, Sendable {
    let url: URL
    /// Seconds of the file. Results count from `start`.
    let start: Double
    let end: Double?
    let format: AVAudioFormat

    func makeAsyncIterator() -> Iterator { Iterator(source: self) }

    struct Iterator: AsyncIteratorProtocol {
        let source: SpeechAudio
        private var reader: Reader?

        init(source: SpeechAudio) { self.source = source }

        mutating func next() async throws -> AnalyzerInput? {
            try Task.checkCancellation()
            let reader = try reader ?? Reader(source)
            self.reader = reader
            return try reader.next().map { AnalyzerInput(buffer: $0) }
        }
    }

    private final class Reader {
        private let file: AVAudioFile
        private let last: AVAudioFramePosition
        private let resampler: AudioResampler
        private var pending: [AVAudioPCMBuffer] = []
        private var hasEnded = false

        init(_ source: SpeechAudio) throws {
            file = try AVAudioFile(forReading: source.url)
            let rate = file.processingFormat.sampleRate
            last = Swift.min(source.end.map { AVAudioFramePosition($0 * rate) } ?? file.length, file.length)
            resampler = try AudioResampler(from: file.processingFormat, to: source.format, mixesChannels: true)
            file.framePosition = Swift.min(AVAudioFramePosition(source.start * rate), last)
        }

        func next() throws -> AVAudioPCMBuffer? {
            while pending.isEmpty, !hasEnded {
                let count = Swift.min(AVAudioFramePosition(file.processingFormat.sampleRate), last - file.framePosition)
                var input: AVAudioPCMBuffer?
                if count > 0 {
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count)) else {
                        throw AudioToolError.renderFailed
                    }
                    try file.read(into: buffer, frameCount: AVAudioFrameCount(count))
                    if buffer.frameLength > 0 { input = buffer }
                }
                hasEnded = input == nil
                try resampler.convert(input) { output in
                    // The resampler uses its buffer again, and the recognizer keeps what it gets.
                    if let copy = output.copy() as? AVAudioPCMBuffer { pending.append(copy) }
                }
            }
            return pending.isEmpty ? nil : pending.removeFirst()
        }
    }
}
