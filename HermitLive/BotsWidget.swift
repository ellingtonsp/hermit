import AppIntents
import SwiftUI
import WidgetKit

/// Your bots as faces, each with a ring that says how it's doing: red when it needs you, its own color in an
/// open arc while it works, and a count when it has something new.
struct BotsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Bots", provider: InboxProvider()) { entry in
            UnlessLocked { BotsWidgetView(snapshot: entry.snapshot) }
                .containerBackground(for: .widget) { Color(white: 0.07) }
        }
        .configurationDisplayName("Bots")
        .description("Who's working, who needs you, and who's quiet.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// One bot, with buttons to dictate to it or call it.
struct BotWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Bot", intent: PickBotWidgetIntent.self, provider: BotProvider()) { entry in
            UnlessLocked { BotWidgetView(item: entry.item, opened: entry.opened) }
                .containerBackground(for: .widget) { Color(white: 0.07) }
        }
        .configurationDisplayName("A Bot")
        .description("One bot, a tap from talking to it.")
        .supportedFamilies([.systemSmall])
        .notForCarPlay()
    }
}

struct PickBotWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Bot"

    @Parameter(title: "Bot") var bot: WidgetBot?
}

extension InboxSnapshot {
    /// The app saves this when it looks, so "working" is only believed for a while after.
    static let workingLasts: TimeInterval = 10 * 60

    /// As it should read at `date`: a bot that was working long ago is shown as quiet, and an answer that
    /// failed a while ago isn't mentioned any more.
    func at(_ date: Date) -> InboxSnapshot {
        var copy = self
        let old = date.timeIntervalSince(updated) >= Self.workingLasts
        copy.items = items.map { item in
            var item = item
            if old { item.working = false }
            if let failed = item.approval?.failedAt, date.timeIntervalSince(failed) >= Self.problemLasts {
                item.approval?.problem = nil
            }
            return item
        }
        return copy
    }

    /// When a widget should draw: now, and again when "working" or a failed answer stops being shown.
    func moments(from now: Date) -> [Date] {
        var ends = items.compactMap { $0.approval?.failedAt?.addingTimeInterval(Self.problemLasts) }
        if items.contains(where: { $0.working == true }) { ends.append(updated.addingTimeInterval(Self.workingLasts)) }
        return [now] + Set(ends.filter { $0 > now }).sorted()
    }
}

extension InboxSnapshot.Item {
    enum Mood { case needs, working, unread, quiet }

    var mood: Mood {
        if need != nil { return .needs }
        if working == true { return .working }
        return unread > 0 ? .unread : .quiet
    }

    /// A word or two under the name.
    var moodText: String {
        switch mood {
        case .needs: "Needs you"
        case .working: "Working"
        case .unread: "\(unread) new"
        case .quiet: ""
        }
    }
}

struct BotTimelineEntry: TimelineEntry {
    let date: Date
    let item: InboxSnapshot.Item?
    /// Whether the app has ever saved an inbox, which tells "pick a bot" from "open Hermit once".
    let opened: Bool
}

struct BotProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BotTimelineEntry {
        BotTimelineEntry(date: .now, item: InboxSnapshot.sample.items.first, opened: true)
    }

    func snapshot(for configuration: PickBotWidgetIntent, in context: Context) async -> BotTimelineEntry {
        context.isPreview ? placeholder(in: context) : entry(configuration, snapshot: InboxSnapshot.load(), date: .now)
    }

    func timeline(for configuration: PickBotWidgetIntent, in context: Context) async -> Timeline<BotTimelineEntry> {
        let snapshot = InboxSnapshot.load()
        let moments = snapshot?.moments(from: .now) ?? [.now]
        return Timeline(entries: moments.map { entry(configuration, snapshot: snapshot?.at($0), date: $0) },
                        policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    private func entry(_ configuration: PickBotWidgetIntent, snapshot: InboxSnapshot?, date: Date) -> BotTimelineEntry {
        let items = snapshot?.items ?? []
        let item = items.first { $0.profile == configuration.bot?.id }
            ?? items.min { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return BotTimelineEntry(date: date, item: item, opened: snapshot != nil)
    }
}

/// A face inside its ring.
struct RingedFace: View {
    let item: InboxSnapshot.Item
    var size: CGFloat

    private var color: Color { Color(hex: item.colorHex) }

    var body: some View {
        ZStack {
            Face(profile: item.profile, color: color, size: size * 0.78)
            ring
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) { badge }
    }

    @ViewBuilder private var ring: some View {
        let width = max(2, size * 0.05)
        switch item.mood {
        case .needs: Circle().strokeBorder(Color.red, lineWidth: width)
        // An open arc, so working reads apart from a closed ring even without color.
        case .working:
            Circle().inset(by: width / 2).trim(from: 0.08, to: 0.8)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        case .unread: Circle().strokeBorder(color.opacity(0.55), lineWidth: width)
        case .quiet: Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: width)
        }
    }

    @ViewBuilder private var badge: some View {
        let side = max(14, size * 0.32)
        switch item.mood {
        case .needs:
            Image(systemName: "hand.raised.fill").font(.system(size: side * 0.55, weight: .bold)).foregroundStyle(.white)
                .frame(width: side, height: side).background(Color.red, in: Circle())
        case .unread:
            Text("\(min(item.unread, 99))").font(.system(size: side * 0.6, weight: .bold)).foregroundStyle(.black)
                .frame(minWidth: side, minHeight: side).background(color, in: Capsule())
        default: EmptyView()
        }
    }
}

private struct BotsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: InboxSnapshot?

    /// Whoever needs you first, then whoever's working, then the rest as the inbox has them.
    private var items: [InboxSnapshot.Item] {
        let all = snapshot?.items ?? []
        return all.filter { $0.mood == .needs } + all.filter { $0.mood == .working }
            + all.filter { $0.mood == .unread } + all.filter { $0.mood == .quiet }
    }

    var body: some View {
        if items.isEmpty {
            VStack(spacing: 4) {
                Text("Hermit").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                Text(snapshot == nil ? "Open Hermit once to start" : "No bots yet").font(.system(size: 12)).foregroundStyle(.gray)
            }
        } else if family == .systemSmall {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { cell(0); cell(1) }
                GridRow { cell(2); cell(3) }
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(items.prefix(4)) { item in
                    Link(destination: chat(item)) {
                        VStack(spacing: 5) {
                            RingedFace(item: item, size: 58)
                            Text(item.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(item.moodText).font(.system(size: 11))
                                .foregroundStyle(item.mood == .needs ? Color.red : .gray).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ index: Int) -> some View {
        if items.indices.contains(index) {
            Link(destination: chat(items[index])) { RingedFace(item: items[index], size: 56) }
        } else {
            Color.clear.frame(width: 56, height: 56)
        }
    }

    private func chat(_ item: InboxSnapshot.Item) -> URL {
        URL(string: "hermit://chat/\(item.profile)") ?? URL(string: "hermit://")!
    }
}

private struct BotWidgetView: View {
    let item: InboxSnapshot.Item?
    let opened: Bool

    var body: some View {
        if let item {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    RingedFace(item: item, size: 48)
                    Spacer(minLength: 0)
                }
                Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(item.moodText.isEmpty ? " " : item.moodText).font(.system(size: 11))
                    .foregroundStyle(item.mood == .needs ? Color.red : .gray).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    button("mic.fill", to: BotAction.dictate.url(profile: item.profile), filled: true, color: Color(hex: item.colorHex))
                    button("phone.fill", to: BotAction.call.url(profile: item.profile), filled: false, color: .white)
                }
            }
            .widgetURL(URL(string: "hermit://chat/\(item.profile)"))
        } else {
            VStack(spacing: 4) {
                Text("Hermit").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                Text(opened ? "No bots yet" : "Open Hermit once to start").font(.system(size: 12)).foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func button(_ symbol: String, to url: URL, filled: Bool, color: Color) -> some View {
        Link(destination: url) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(filled ? Color.black : .white)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(filled ? color : Color.white.opacity(0.14), in: Capsule())
        }
    }
}
