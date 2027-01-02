import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HermesLiveBundle: WidgetBundle {
    var body: some Widget {
        BotActivityWidget()
        InboxWidget()
        BotsWidget()
        BotWidget()
        PinnedCardWidget()
        AskBotControl()
        CallBotControl()
    }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex, radix: 16) ?? 0x8E8E93
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

extension WidgetConfiguration {
    /// For a small widget that shows message words, or is mostly a way into the app, which can't open in a car. iPhone's
    /// CarPlay settings then list it as not made for CarPlay. It can still be added there, words and all.
    func notForCarPlay() -> some WidgetConfiguration {
        var places: [WidgetLocation] = []
        if #available(iOS 26.0, *) { places = [.carPlay] }
        return disfavoredLocations(places, for: [.systemSmall])
    }
}

/// A widget's own view, or only that Hermit is locked while its lock is on.
struct UnlessLocked<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: Content

    var body: some View {
        if !WidgetLock.isOn {
            content
        } else if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "lock.fill").font(.system(size: 20)).accessibilityLabel("Hermit is locked")
            }
        } else if family == .accessoryRectangular {
            Label("Hermit is locked", systemImage: "lock.fill").font(.headline)
        } else {
            VStack(spacing: 4) {
                Image(systemName: "lock.fill").font(.system(size: 18)).foregroundStyle(.gray)
                Text("Hermit is locked").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text("Bots and cards show here while its lock is off").font(.system(size: 11))
                    .foregroundStyle(.gray).multilineTextAlignment(.center)
            }
        }
    }
}

/// The app saves a small copy of each face here, because the Dynamic Island won't draw large images.
struct Face: View {
    let profile: String
    let color: Color
    var size: CGFloat

    private var image: UIImage? {
        let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.group)
        return folder.flatMap { UIImage(contentsOfFile: $0.appending(path: "\(profile)-small.png").path()) }
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Circle().fill(color)
            }
        }
        .frame(width: size, height: size)
        .unredacted()
    }
}

/// A bot's face on an activity, or a plain lock while Hermit's lock is on.
private struct ActivityFace: View {
    let bot: BotActivityAttributes
    var size: CGFloat

    var body: some View {
        if WidgetLock.isOn {
            Image(systemName: "lock.fill").font(.system(size: size * 0.5)).foregroundStyle(.secondary).frame(width: size, height: size)
        } else {
            Face(profile: bot.profile, color: bot.color, size: size)
        }
    }
}

extension BotActivityAttributes {
    /// While Hermit's lock is on, an activity says that something is working or waits, and not who or what.
    var shownName: String { WidgetLock.isOn ? "Hermit" : botName }
    var shownColor: Color { WidgetLock.isOn ? .gray : color }
}

extension BotActivityAttributes.ContentState {
    /// Without the step, the request, or Allow and Deny, which can't be answered unread, while the lock is on.
    var shown: Self {
        guard WidgetLock.isOn else { return self }
        let said = switch phase {
        case .working: "Working"
        case .needs: "Needs you"
        case .done: "Done"
        }
        return Self(phase: phase, status: said)
    }
}

extension BotActivityAttributes {
    /// The bot's color. The Mac doesn't know it, so an activity it started looks it up in what the app saved.
    var color: Color {
        if !colorHex.isEmpty { return Color(hex: colorHex) }
        return Color(hex: InboxSnapshot.load()?.items.first { $0.profile == profile }?.colorHex ?? "")
    }
}

/// Allow and Deny for an approval, on the activity or the widget.
struct AnswerButtons: View {
    let profile: String
    let session: String
    let prompt: String
    let generation: Int
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            button("Deny", allow: false)
            button("Allow", allow: true)
        }
    }

    private func button(_ title: String, allow: Bool) -> some View {
        Button(intent: AnswerApprovalIntent(profile: profile, session: session, prompt: prompt,
                                            generation: generation, allow: allow)) {
            Text(title)
                .font(.system(size: compact ? 12 : 15, weight: .semibold))
                .frame(maxWidth: compact ? nil : .infinity)
                .padding(.horizontal, compact ? 10 : 0)
                .padding(.vertical, compact ? 5 : 9)
                .foregroundStyle(allow ? Color.black : .white)
                .background(allow ? Color.white : Color.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A step's mark: a symbol, or a connector's own icon when the app has fetched it.
struct StepMark: View {
    /// An SF Symbol, or `app:<site>`.
    let mark: String
    /// The symbol to show for a site with no icon here.
    var fallback = ActivityIcon.connector
    var size: CGFloat = 16

    private var site: String? {
        mark.hasPrefix(ActivityIcon.appPrefix) ? String(mark.dropFirst(ActivityIcon.appPrefix.count)) : nil
    }

    /// Drawn small: a Live Activity that holds a large picture isn't shown at all.
    private var image: UIImage? {
        guard let site, let file = ActivityIcon.iconFile(host: site) else { return nil }
        return UIImage(contentsOfFile: file.path())?.preparingThumbnail(of: CGSize(width: 60, height: 60))
    }

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(size * 0.08)
                .background(Color.white)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
                .unredacted()
        } else {
            Image(systemName: site == nil ? mark : fallback)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

/// The steps so far, as their icons, ending on the one it's doing now.
private struct Trail: View {
    let state: BotActivityAttributes.ContentState
    let color: Color

    var body: some View {
        if let trail = state.trail, !trail.isEmpty, state.phase == .working {
            HStack(spacing: 6) {
                ForEach(Array(trail.enumerated()), id: \.offset) { _, icon in
                    StepMark(mark: icon).frame(width: 18).opacity(icon.hasPrefix(ActivityIcon.appPrefix) ? 0.7 : 1)
                    Capsule().fill(.tertiary).frame(width: 8, height: 1.5)
                }
                StepMark(mark: state.mark, fallback: state.symbol).frame(width: 18).foregroundStyle(color)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.tertiary)
        }
    }
}

/// What waits on you, and Allow and Deny when it's an approval that can be read here.
private struct Waiting: View {
    let context: ActivityViewContext<BotActivityAttributes>

    var body: some View {
        let state = context.state.shown
        if state.phase != .working {
            if let detail = state.detail {
                Text(detail).font(.system(size: 14)).lineLimit(2)
            }
            // Allow or Deny didn't go through. The buttons stay, to try again.
            if state.phase == .needs, let problem = state.problem {
                Text(problem).font(.system(size: 13, weight: .medium)).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.8)
            }
            if state.phase == .needs, state.detail != nil, let prompt = state.prompt, let generation = state.generation {
                AnswerButtons(profile: context.attributes.profile, session: context.attributes.session,
                              prompt: prompt, generation: generation)
            }
        }
    }
}

extension BotActivityAttributes.ContentState {
    /// The step's icon, or one that fits the phase when the bridge didn't send one.
    /// The connector's site when the step calls one, or the step's symbol.
    var mark: String {
        if phase == .working, let app { return ActivityIcon.appPrefix + app }
        return symbol
    }

    var symbol: String {
        switch phase {
        case .needs: ActivityIcon.needs
        case .done: ActivityIcon.done
        case .working: icon ?? ActivityIcon.thinking
        }
    }
}

private struct StatusLine: View {
    let state: BotActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            StepMark(mark: state.mark, fallback: state.symbol, size: 15)
                .font(.system(size: 13, weight: .medium))
            Text(state.status).lineLimit(1)
        }
        .font(.system(size: 15))
        .foregroundStyle(state.phase == .needs ? Color.red : .secondary)
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<BotActivityAttributes>

    private var state: BotActivityAttributes.ContentState { context.state.shown }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ActivityFace(bot: context.attributes, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.shownName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    StatusLine(state: state)
                }
                Spacer(minLength: 8)
                if state.phase == .working {
                    Text(timerInterval: context.attributes.started...Date.distantFuture, countsDown: false)
                        .font(.system(size: 14))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 52)
                }
            }
            Trail(state: state, color: context.attributes.shownColor)
            Waiting(context: context)
        }
        .padding(14)
    }
}

/// The Lock Screen's view, or the small one a watch's Smart Stack and CarPlay's Dashboard both ask for.
private struct ActivityView: View {
    @Environment(\.activityFamily) private var family
    let context: ActivityViewContext<BotActivityAttributes>

    var body: some View {
        if family == .small {
            SmallActivityView(bot: context.attributes, state: context.state)
        } else {
            LockScreenView(context: context).activityBackgroundTint(nil)
        }
    }
}

/// On a wrist or in a car, and it can't tell which, so other people may be looking and a driver may be: who, one
/// word or step, and how long. Never what was asked, and no Allow or Deny.
struct SmallActivityView: View {
    let bot: BotActivityAttributes
    let state: BotActivityAttributes.ContentState

    /// Only a step comes from the Mac. The rest are fixed, since a status can also say why an answer failed.
    private var words: String {
        switch state.phase {
        case .working: state.shown.status
        case .needs: "Needs you"
        case .done: "Done"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 3) {
                ActivityFace(bot: bot, size: 32)
                // Under the face, so the step has the room beside it.
                if state.phase == .working {
                    Text(timerInterval: bot.started...Date.distantFuture, countsDown: false)
                        .font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
            }
            .frame(width: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(bot.shownName).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                HStack(spacing: 4) {
                    // Also apart from each other without color.
                    if state.phase != .working {
                        Image(systemName: state.symbol).font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                    }
                    Text(words).lineLimit(2).minimumScaleFactor(0.85)
                }
                .font(.system(size: 13))
                .foregroundStyle(state.phase == .needs ? Color.red : .secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct BotActivityWidget: Widget {
    /// The conversation it's about, which may not be the one the bot's chat is showing.
    private static func chat(_ bot: BotActivityAttributes) -> URL? {
        URL(string: "hermit://chat/\(bot.profile)?session=\(bot.session)")
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BotActivityAttributes.self) { context in
            ActivityView(context: context)
                .widgetURL(Self.chat(context.attributes))
        } dynamicIsland: { context in
            let color = context.attributes.shownColor, state = context.state.shown
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivityFace(bot: context.attributes, size: 40).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.shownName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        StatusLine(state: state)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Trail(state: state, color: color)
                        Waiting(context: context)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                ActivityFace(bot: context.attributes, size: 22)
            } compactTrailing: {
                switch state.phase {
                case .needs: Image(systemName: "hand.raised.fill").foregroundStyle(.red)
                case .done: Image(systemName: "checkmark").foregroundStyle(color)
                case .working:
                    // What it's doing, then the running timer, which shows it's alive.
                    HStack(spacing: 4) {
                        StepMark(mark: state.mark, fallback: state.symbol, size: 15)
                            .font(.system(size: 12, weight: .semibold))
                        Text(timerInterval: context.attributes.started...Date.distantFuture, countsDown: false)
                            .font(.system(size: 13, weight: .medium))
                            .monospacedDigit()
                            .frame(maxWidth: 40)
                    }
                    .foregroundStyle(color)
                }
            } minimal: {
                ActivityFace(bot: context.attributes, size: 22)
            }
            .widgetURL(Self.chat(context.attributes))
            .keylineTint(color)
        }
        .supplementalActivityFamilies([.small])
    }
}
