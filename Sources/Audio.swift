import AVFoundation

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

let engineRate = 16_000.0

/// 48kHz 등 어떤 형식이든 16kHz 한 채널로 바꾼다. 조각을 이어 넣어도 된다.
final class Resampler {
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    private let ratio: Double

    init(from input: AVAudioFormat) throws {
        output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: engineRate, channels: 1, interleaved: false)!
        guard let c = AVAudioConverter(from: input, to: output) else {
            throw AppError(t("이 소리 형식은 읽을 수 없어요: ", "Unsupported audio format: ") + "\(input)")
        }
        // 채널이 여러 개면 첫 채널만 쓴다. 섞으면 비어 있는 채널 때문에 작아진다.
        if input.channelCount > 1 { c.channelMap = [0] }
        c.sampleRateConverterQuality = AVAudioQuality.high.rawValue
        converter = c
        ratio = engineRate / input.sampleRate
    }

    func push(_ buffer: AVAudioPCMBuffer) -> [Float] { run(buffer) }
    func finish() -> [Float] { run(nil) }

    private func run(_ buffer: AVAudioPCMBuffer?) -> [Float] {
        var result: [Float] = []
        var pending = buffer
        let capacity = AVAudioFrameCount(Double(buffer?.frameLength ?? 4096) * ratio) + 1024
        while true {
            guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return result }
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, state in
                if let b = pending { pending = nil; state.pointee = .haveData; return b }
                state.pointee = buffer == nil ? .endOfStream : .noDataNow
                return nil
            }
            if out.frameLength > 0 {
                result.append(contentsOf: UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
            }
            if status != .haveData || out.frameLength == 0 { return result }
        }
    }
}

func loadAudio(_ path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let resampler = try Resampler(from: file.processingFormat)
    var pcm: [Float] = []
    while file.framePosition < file.length {
        guard let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 48_000) else { break }
        try file.read(into: b)
        if b.frameLength == 0 { break }
        pcm += resampler.push(b)
    }
    return pcm + resampler.finish()
}
