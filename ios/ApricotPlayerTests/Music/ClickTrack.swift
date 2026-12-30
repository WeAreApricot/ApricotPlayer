import AVFoundation
import Foundation
import Testing

/// A generated rhythm: a short low beat over quiet noise.
enum ClickTrack {
    static let rate = 11_025.0

    static func samples(bpm: Double, seconds: Double) -> [Float] {
        let period = 60 / bpm
        return (0..<Int(seconds * rate)).map { index in
            let time = (Double(index) / rate).truncatingRemainder(dividingBy: period)
            return Float(sin(time * 80 * 2 * .pi) * exp(-time * 25) * 0.7)
        }
    }

    static func write(_ samples: [Float], to url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16
        ])
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let channel = try #require(buffer.floatChannelData)[0]
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        try file.write(from: buffer)
    }
}
