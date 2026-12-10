import AVFoundation
import Foundation

/// What dictation and local calls did, one line each, in Documents/voice.log, which `scripts/dev.sh voice`
/// fetches. Only Hermit Dev and debug builds write it. Never the words: lengths, levels, timings and errors.
enum VoiceLog {
    static let isOn: Bool = {
        #if DEBUG
        true
        #else
        AppIdentity.isDev
        #endif
    }()

    private static let queue = DispatchQueue(label: "voice-log")
    private static let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
        .appending(path: "voice.log")
    private static let maxBytes = 400_000

    static func note(_ text: @autoclosure () -> String) {
        guard isOn, let url else { return }
        let line = "\(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true))) \(text())\n"
        queue.async {
            if let handle = try? FileHandle(forWritingTo: url) {
                // Starts over once it's long, so it never grows without end.
                if let size = try? handle.seekToEnd(), size > maxBytes { try? handle.truncate(atOffset: 0) }
                try? handle.write(contentsOf: Data(line.utf8))
                try? handle.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }

    /// The audio session as it is now: what it's set to, where sound comes from and goes, and how fast.
    static func session(_ label: String) {
        guard isOn else { return }
        let audio = AVAudioSession.sharedInstance()
        let route = audio.currentRoute
        let inputs = route.inputs.map(\.portType.rawValue).joined(separator: ",")
        let outputs = route.outputs.map(\.portType.rawValue).joined(separator: ",")
        note("\(label): session \(audio.category.rawValue) \(audio.mode.rawValue) rate \(Int(audio.sampleRate)) "
             + "in [\(inputs)] x\(audio.inputNumberOfChannels) gain \(audio.isInputGainSettable ? String(audio.inputGain) : "fixed") "
             + "out [\(outputs)] permission \(AVAudioApplication.shared.recordPermission == .granted)")
    }
}
