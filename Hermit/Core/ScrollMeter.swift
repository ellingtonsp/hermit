import SwiftUI
import UIKit

/// Counts late frames in a chat, for the "Show scrolling stats" setting. A frame is late when the
/// screen had to wait more than half a frame longer than it should for the app.
@MainActor
@Observable
final class ScrollMeter: NSObject {
    static let key = "showScrollStats"
    static let shared = ScrollMeter()

    private(set) var summary = ""

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var opened: CFTimeInterval = 0
    @ObservationIgnored private var openMs = 0
    @ObservationIgnored private var hertz = 0
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var late = 0
    @ObservationIgnored private var worst = 0
    @ObservationIgnored private var scrolling = false

    /// On unless switched off in a Dev build, where it's the point. Off unless switched on anywhere else.
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? AppIdentity.isDev }
    /// Whose chat is open, for the log.
    @ObservationIgnored var chat = ""

    /// A chat's list was just created.
    func open() {
        guard Self.isOn else { return }
        stop()
        opened = CACurrentMediaTime()
        openMs = 0
        frames = 0
        late = 0
        worst = 0
        last = 0
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The first messages are on screen.
    func shown() {
        guard link != nil, openMs == 0 else { return }
        openMs = max(1, Int((CACurrentMediaTime() - opened) * 1000))
        publish()
    }

    func scrolling(_ value: Bool) { scrolling = value }

    func stop() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        publish()
        record()
    }

    /// One line per chat visit in Documents/scroll-stats.log, which `scripts/dev.sh stats` fetches from a Dev build.
    private func record() {
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let line = "\(Date.now.formatted(.iso8601)) build \(version) \(chat.isEmpty ? "chat" : chat): \(summary)\n"
        let url = folder.appending(path: "scroll-stats.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        defer { last = link.timestamp }
        let expected = link.targetTimestamp - link.timestamp
        if expected > 0 { hertz = Int((1 / expected).rounded()) }
        guard last > 0, expected > 0 else { return }
        ticks += 1
        // Keeps the refresh rate current while idle, since the phone lowers it when nothing moves.
        if !scrolling {
            if ticks % 60 == 0, openMs > 0 { publish() }
            return
        }
        frames += 1
        let gap = link.timestamp - last
        if gap > expected * 1.5 {
            late += 1
            worst = max(worst, Int(gap * 1000))
        }
        if frames % 30 == 0 { publish() }
    }

    private func publish() {
        let share = frames > 0 ? String(format: "%.1f", Double(late) / Double(frames) * 100) : "0"
        summary = "open \(openMs) ms · \(hertz) Hz · late \(late)/\(frames) (\(share)%) · worst \(worst) ms"
    }
}

/// The line of numbers at the top of a chat while the setting is on.
struct ScrollStatsChip: View {
    @AppStorage(ScrollMeter.key) private var isOn = AppIdentity.isDev
    @State private var meter = ScrollMeter.shared

    var body: some View {
        if isOn, !meter.summary.isEmpty {
            Text(meter.summary)
                .font(.system(size: scaled(11), weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glass(Capsule())
                .onTapGesture { UIPasteboard.general.string = meter.summary }
                .accessibilityLabel("Scrolling stats: \(meter.summary)")
        }
    }
}
