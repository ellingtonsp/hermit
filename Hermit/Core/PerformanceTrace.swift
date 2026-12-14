import Foundation

/// Local development timings. Correlates stages without logging bots, sessions, messages or audio.
/// Uses the existing bounded, background-written voice log so `scripts/dev.sh voice` collects it.
struct PerformanceTrace: Sendable {
    private let name: String
    private let id = String(UUID().uuidString.prefix(8))
    private let started = ContinuousClock.now

    init(_ name: String) { self.name = name }

    func mark(_ stage: String, count: Int? = nil) {
        guard VoiceLog.isOn else { return }
        let elapsed = started.duration(to: .now).components
        let milliseconds = Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15
        VoiceLog.note("performance \(name) \(id): \(stage) \(Int(milliseconds)) ms"
                      + (count.map { " count=\($0)" } ?? ""))
    }
}
