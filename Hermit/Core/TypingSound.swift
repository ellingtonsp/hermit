import AVFoundation

/// Soft keystrokes while a job runs, so silence reads as work. Generated here, so there's no audio
/// file, and played by the app rather than the model, so it adds no cost or delay.
@MainActor
final class TypingSound {
    private var player: AVAudioPlayer?
    private let quiet: Float = 0.05

    private static func makeLoop() -> Data {
        let rate = 44_100, seconds = 9
        var samples = [Int16](repeating: 0, count: rate * seconds)
        var position = rate / 5
        while position < samples.count - rate / 4 {
            let length = Int.random(in: 300...620)
            let strength = Double.random(in: 0.25...0.6)
            for index in 0..<length where position + index < samples.count {
                let decay = exp(-Double(index) / (Double(length) / 4.5))
                samples[position + index] = Int16(Double.random(in: -1...1) * decay * strength * 12_000)
            }
            // Mostly quick taps, with the odd pause to think.
            let thinking = Int.random(in: 0..<9) == 0
            position += thinking ? Int.random(in: 16_000...34_000) : Int.random(in: 3_400...9_500)
        }
        let body = samples.withUnsafeBytes { Data($0) }
        var wav = Data("RIFF".utf8)
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { wav.append(contentsOf: $0) } }
        append(UInt32(36 + body.count))
        wav.append(Data("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(rate))
        append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        wav.append(Data("data".utf8))
        append(UInt32(body.count))
        wav.append(body)
        return wav
    }

    func start() {
        if player == nil {
            player = try? AVAudioPlayer(data: Self.makeLoop(), fileTypeHint: AVFileType.wav.rawValue)
            player?.numberOfLoops = -1
            player?.volume = 0
        }
        player?.play()
        player?.setVolume(quiet, fadeDuration: 0.6)
    }

    /// Dips under speech so it never competes with a voice.
    func duck(_ ducked: Bool) { player?.setVolume(ducked ? 0 : quiet, fadeDuration: 0.25) }

    func stop() {
        player?.setVolume(0, fadeDuration: 0.3)
        let finished = player
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            finished?.pause()
        }
    }
}
