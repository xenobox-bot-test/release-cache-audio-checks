import AVFoundation

protocol AudioInput {
    func start(_ receive: @escaping (AVAudioPCMBuffer) -> Void) throws
    func stop()
}

enum AudioFailure: Error {
    case noBuffer
    case notStarted
}

func tone(seconds: Double, format: AVAudioFormat) throws -> AVAudioPCMBuffer {
    let frames = AVAudioFrameCount(seconds * format.sampleRate)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let channels = buffer.floatChannelData else {
        throw AudioFailure.noBuffer
    }
    buffer.frameLength = frames
    for channel in 0..<Int(format.channelCount) {
        for frame in 0..<Int(frames) {
            channels[channel][frame] = 0.5 * sin(2 * .pi * 440 * Float(frame) / Float(format.sampleRate))
        }
    }
    return buffer
}

func level(_ buffer: AVAudioPCMBuffer) -> Float {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
    var sum: Float = 0
    for frame in 0..<Int(buffer.frameLength) { sum += samples[frame] * samples[frame] }
    return (sum / Float(buffer.frameLength)).squareRoot()
}

final class ToneInput: AudioInput {
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!

    func start(_ receive: @escaping (AVAudioPCMBuffer) -> Void) throws {
        for _ in 0..<5 { receive(try tone(seconds: 0.1, format: format)) }
    }

    func stop() {}
}

final class Recorder {
    private let input: AudioInput
    private var file: AVAudioFile?
    private(set) var failure: Error?

    init(input: AudioInput) {
        self.input = input
    }

    func start(writingTo url: URL, format: AVAudioFormat) throws {
        file = try AVAudioFile(forWriting: url, settings: format.settings)
        try input.start { [weak self] buffer in
            do { try self?.file?.write(from: buffer) } catch { self?.failure = error }
        }
    }

    func stop() {
        input.stop()
        file = nil
    }
}
