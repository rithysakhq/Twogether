import AVFAudio
import Foundation
import Testing

/// Encode and decode without requesting microphone access or routing sound.
enum SyntheticTone {
    static func encode(in folder: URL, frequency: Double) throws -> Data {
        let url = folder.appending(path: UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let sound = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000
        ])
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: 44_100))
        pcm.frameLength = pcm.frameCapacity
        let samples = try #require(pcm.floatChannelData?[0])
        for n in 0..<Int(pcm.frameLength) {
            samples[n] = Float(0.1 * sin(2 * Double.pi * Double(n) * frequency / 44_100))
        }
        try sound.write(from: pcm)
        sound.close()
        return try Data(contentsOf: url)
    }

    static func verify(_ data: Data, in folder: URL) throws {
        let url = folder.appending(path: UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        let input = try AVAudioFile(forReading: url)
        defer { input.close() }
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 44_100))
        try input.read(into: pcm)
        #expect(pcm.frameLength > 40_000)
        let channel = try #require(pcm.floatChannelData?[0])
        let samples = UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength))
        #expect(samples.contains { abs($0) > 0.03 })
    }
}
