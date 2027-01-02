import SwiftUI
import WidgetKit

/// What needs you, on the Home Screen and Lock Screen. It shows the app's last saved inbox,
/// which refreshes whenever the app checks in with the Mac.
struct InboxWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Inbox", provider: InboxProvider()) { entry in
            UnlessLocked { InboxWidgetView(snapshot: entry.snapshot) }
                .containerBackground(for: .widget) { Color(white: 0.07) }
        }
        .configurationDisplayName("Hermit")
        .description("Bots that need you, and unread messages.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
        .notForCarPlay()
    }
}

struct InboxTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: InboxSnapshot?
}

struct InboxProvider: TimelineProvider {
    func placeholder(in context: Context) -> InboxTimelineEntry { InboxTimelineEntry(date: .now, snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (InboxTimelineEntry) -> Void) {
        completion(InboxTimelineEntry(date: .now, snapshot: context.isPreview ? .sample : InboxSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<InboxTimelineEntry>) -> Void) {
        // The app asks for a reload when the inbox changes, so this only re-reads now and then.
        let snapshot = InboxSnapshot.load()
        let moments = snapshot?.moments(from: .now) ?? [.now]
        completion(Timeline(entries: moments.map { InboxTimelineEntry(date: $0, snapshot: snapshot?.at($0)) },
                            policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

private struct InboxWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: InboxSnapshot?

    private var waiting: [InboxSnapshot.Item] { snapshot?.waiting ?? [] }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(waiting.count)").font(.system(size: 22, weight: .semibold))
                    Image(systemName: waiting.isEmpty ? "checkmark" : "hand.raised.fill").font(.system(size: 10))
                }
            }
            .widgetURL(waiting.first.map(chatURL))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let first = waiting.first {
                    Text(first.name).font(.headline).lineLimit(1)
                    Text(first.need ?? first.preview).lineLimit(2)
                    if waiting.count > 1 { Text("+\(waiting.count - 1) more").foregroundStyle(.secondary) }
                } else {
                    Text("Hermit").font(.headline)
                    Text("All caught up")
                }
            }
            .widgetURL(waiting.first.map(chatURL))
        default:
            list(limit: family == .systemSmall ? 2 : 3)
        }
    }

    private func list(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if waiting.isEmpty {
                Spacer()
                Text("All caught up").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                Text(snapshot == nil ? "Open Hermit once to start" : "Nothing needs you")
                    .font(.system(size: 12)).foregroundStyle(.gray)
                Spacer()
            } else {
                ForEach(waiting.prefix(limit)) { item in
                    Link(destination: chatURL(item)) { row(item) }
                }
                Spacer(minLength: 0)
                if waiting.count > limit {
                    Text("+\(waiting.count - limit) more").font(.system(size: 11)).foregroundStyle(.gray)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ item: InboxSnapshot.Item) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color(hex: item.colorHex)).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                // An approval that can be allowed here says what it's for, since that's what you'd be allowing.
                Text(family == .systemMedium ? item.approval?.detail ?? item.need ?? item.preview : item.need ?? item.preview)
                    .font(.system(size: 12))
                    .foregroundStyle(item.need?.hasPrefix("Needs your OK") == true ? .red : .gray).lineLimit(1)
                // Allow or Deny here didn't go through. The buttons stay, to try again.
                if let problem = item.approval?.problem, family == .systemMedium {
                    Text(problem).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
            if let approval = item.approval, family == .systemMedium {
                AnswerButtons(profile: item.profile, session: approval.session, prompt: approval.prompt,
                              generation: approval.generation, compact: true)
            } else if item.unread > 0 {
                Text("\(item.unread)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color(hex: item.colorHex), in: Capsule())
            }
        }
    }

    private func chatURL(_ item: InboxSnapshot.Item) -> URL {
        URL(string: "hermit://chat/\(item.profile)") ?? URL(string: "hermit://")!
    }
}

extension InboxSnapshot {
    static let sample = InboxSnapshot(items: [
        .init(profile: "chief-of-staff", name: "Chief of Staff", preview: "Your 10:00 is confirmed", unread: 2, need: nil, colorHex: "8FE3D6"),
        .init(profile: "legal", name: "Legal Desk", preview: "", unread: 0, need: "Needs your OK", colorHex: "E5484D",
              approval: .init(session: "sample", prompt: "sample", generation: 0, detail: "Send the signed copy")),
        .init(profile: "research", name: "Research", preview: "Reading the filings", unread: 0, need: nil, colorHex: "F2C14E", working: true),
        .init(profile: "family", name: "Family", preview: "Dinner is at seven", unread: 0, need: nil, colorHex: "9B8CFF"),
    ], updated: .now)
}
