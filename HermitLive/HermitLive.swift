import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HermesLiveBundle: WidgetBundle {
    var body: some Widget {
        BotActivityWidget()
        InboxWidget()
    }
}

private extension Color {
    init(hex: String) {
        let value = UInt64(hex, radix: 16) ?? 0x8E8E93
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// The app saves a small copy of each face here, because the Dynamic Island won't draw large images.
private struct Face: View {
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

extension BotActivityAttributes.ContentState {
    /// The step's icon, or one that fits the phase when the bridge didn't send one.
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
            Image(systemName: state.symbol)
                .font(.system(size: 13, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
            Text(state.status).lineLimit(1)
        }
        .font(.system(size: 15))
        .foregroundStyle(state.phase == .needs ? Color.red : .secondary)
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<BotActivityAttributes>

    private var state: BotActivityAttributes.ContentState { context.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Face(profile: context.attributes.profile, color: Color(hex: context.attributes.colorHex), size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.botName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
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
            if let detail = state.detail, state.phase != .working {
                Text(detail).font(.system(size: 14)).lineLimit(2)
            }
        }
        .padding(14)
    }
}

struct BotActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BotActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let color = Color(hex: context.attributes.colorHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Face(profile: context.attributes.profile, color: color, size: 40).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.botName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        StatusLine(state: context.state)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let detail = context.state.detail, context.state.phase != .working {
                            Text(detail).font(.system(size: 14)).lineLimit(2)
                        }
                    }
                }
            } compactLeading: {
                Face(profile: context.attributes.profile, color: color, size: 22)
            } compactTrailing: {
                switch context.state.phase {
                case .needs: Image(systemName: "hand.raised.fill").foregroundStyle(.red)
                case .done: Image(systemName: "checkmark").foregroundStyle(color)
                case .working:
                    // What it's doing, then the running timer, which shows it's alive.
                    HStack(spacing: 4) {
                        Image(systemName: context.state.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                        Text(timerInterval: context.attributes.started...Date.distantFuture, countsDown: false)
                            .font(.system(size: 13, weight: .medium))
                            .monospacedDigit()
                            .frame(maxWidth: 40)
                    }
                    .foregroundStyle(color)
                }
            } minimal: {
                Face(profile: context.attributes.profile, color: color, size: 22)
            }
            .widgetURL(URL(string: "hermit://chat/\(context.attributes.profile)"))
            .keylineTint(color)
        }
    }
}
