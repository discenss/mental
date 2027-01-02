import AVFoundation
import Foundation
#if DEBUG && targetEnvironment(simulator) && canImport(VergeSpeech)
import VergeSpeech
#endif

/// The input tap and the main actor share these values. Device dictation only needs the level.
final class DictationAudio: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var peak: Float = 0
    private var loudest: Float = 0
    private var frames = 0
    private let rate: Double
    private let keepAudio: Bool

    init(sampleRate: Double, keepAudio: Bool) {
        rate = sampleRate
        self.keepAudio = keepAudio
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        var volume: Float = 0
        for i in 0..<count { volume = max(volume, abs(channel[i * buffer.stride])) }
        lock.lock()
        defer { lock.unlock() }
        peak = max(peak, volume)
        loudest = max(loudest, volume)
        frames += count
        if keepAudio, samples.count < Int(rate * 180) {
            if buffer.stride == 1 {
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: count))
            } else {
                for i in 0..<count { samples.append(channel[i * buffer.stride]) }
            }
        }
    }

    func meter() -> (volume: Float, heard: Bool, seconds: Double) {
        lock.lock()
        defer { peak = 0; lock.unlock() }
        return (min(1, sqrt(peak * 5)), loudest >= 0.003, Double(frames) / rate)
    }

    #if DEBUG && targetEnvironment(simulator) && canImport(VergeSpeech)
    /// Called after the engine stops. The recording stays in memory in Simulator.
    func transcribe(language: String) throws -> String {
        lock.lock()
        var input = samples
        samples = []
        let maxLevel = loudest
        lock.unlock()
        guard maxLevel >= 0.003, input.count > Int(rate * 0.20) else { return "" }
        guard let source = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let target = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let converter = AVAudioConverter(from: source, to: target),
              let raw = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(input.count)),
              let channel = raw.floatChannelData?[0] else { throw Failure.format }
        raw.frameLength = raw.frameCapacity
        let gain: Float = min(8, 0.85 / maxLevel)
        for i in input.indices { channel[i] = input[i] * gain }
        input = []
        let capacity = AVAudioFrameCount(ceil(Double(raw.frameLength) * 16000 / rate)) + 512
        guard let pcm = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { throw Failure.format }
        let provider = OneBuffer(raw)
        var error: NSError?
        let status = converter.convert(to: pcm, error: &error) { _, state in
            provider.take(state)
        }
        guard status != .error, error == nil, pcm.frameLength > 0,
              let bytes = pcm.floatChannelData?[0] else { throw Failure.format }
        guard let text = verge_transcribe(bytes, Int32(pcm.frameLength), language) else { throw Failure.model }
        defer { free(text) }
        return String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum Failure: Error { case format, model }

    private final class OneBuffer: @unchecked Sendable {
        private var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
        func take(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            defer { buffer = nil }
            status.pointee = buffer == nil ? .endOfStream : .haveData
            return buffer
        }
    }
    #endif
}
