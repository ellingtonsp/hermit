import SwiftUI
import WidgetKit

@main
struct HermitWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "needs", provider: Provider()) { entry in
            GlanceView(glance: entry.glance).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Needs You")
        .description("How many things are waiting on you.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let glance: WristGlance
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, glance: WristGlance(nil, now: .now)) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, glance: WristGlance(WristGlance.saved(), now: .now)))
    }

    /// What the last check said, then a dash when it's too old. The watch app reloads this after each new one.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let summary = WristGlance.saved(), now = Date.now
        var entries = [Entry(date: now, glance: WristGlance(summary, now: now))]
        if let ends = summary?.checked?.addingTimeInterval(WristGlance.lasts), ends > now {
            entries.append(Entry(date: ends, glance: WristGlance(summary, now: ends)))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

private struct GlanceView: View {
    let glance: WristGlance
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                Text(glance.words).font(.headline).widgetAccentable()
                if let first = glance.first {
                    Text(first.name).lineLimit(1)
                    Text(first.line).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .privacySensitive(glance.first != nil)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                switch glance.mark {
                case .count(let count): Text(count, format: .number).font(.title2.weight(.semibold)).minimumScaleFactor(0.5).padding(6)
                case .unknown: Text(verbatim: "–").font(.title2.weight(.semibold))
                case .locked: Image(systemName: "lock.fill")
                }
            }
            .widgetAccentable()
            .accessibilityElement()
            .accessibilityLabel("Hermit, \(glance.words)")
        }
    }
}
