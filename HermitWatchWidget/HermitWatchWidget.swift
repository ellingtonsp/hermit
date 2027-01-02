import SwiftUI
import WidgetKit

@main
struct HermitWatchWidgets: WidgetBundle {
    var body: some Widget {
        HermitWatchWidget()
        AskWidget()
    }
}

/// Opens the chat with the bot you last talked to. It says nothing about it, so there's nothing to keep fresh.
struct AskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ask", provider: Still()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill").font(.title3).widgetAccentable()
            }
            .accessibilityElement()
            .accessibilityLabel("Ask your last bot")
            .widgetURL(URL(string: "hermit-watch://ask"))
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Ask a Bot")
        .description("Opens the bot you last talked to.")
        .supportedFamilies([.accessoryCircular])
    }

    private struct Moment: TimelineEntry { let date = Date.now }

    private struct Still: TimelineProvider {
        func placeholder(in context: Context) -> Moment { Moment() }
        func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Moment()) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) { completion(Timeline(entries: [Moment()], policy: .never)) }
    }
}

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
        completion(Entry(date: .now, glance: WristGlance.current(.now)))
    }

    /// What the last check said, then a dash when it's too old. The watch app reloads this after each new one.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let summary = WristGlance.saved(), now = Date.now
        var entries = [Entry(date: now, glance: .current(now))]
        if let ends = summary?.checked?.addingTimeInterval(WristGlance.lasts), ends > now {
            entries.append(Entry(date: ends, glance: .current(ends)))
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
