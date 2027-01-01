import SwiftUI

/// A gated tool call. The agent stays parked until this is answered.
struct ApprovalCard: View {
    let control: PendingControl
    /// The numbers of the jobs taken off its list, when it has one.
    var leftOut: Set<Int> = []
    /// Why its jobs can't be allowed here. Deny still works.
    var problem: String?
    var toggle: (Int) -> Void = { _ in }
    let respond: (String) -> Void
    @Environment(\.cardInset) private var cardInset

    private var keptCount: Int { control.jobs.count { !leftOut.contains($0.index) } }
    private var canAllow: Bool { !control.choosesJobs || (problem == nil && keptCount > 0) }
    private var allowTitle: String {
        control.jobs.isEmpty || keptCount == control.jobs.count || keptCount == 0 ? "Allow" : "Allow \(keptCount) of \(control.jobs.count)"
    }

    private func title(for choice: String) -> String {
        switch choice {
        case "once": "Allow Once"
        case "session": "Allow for This Chat"
        case "always": "Always Allow"
        default: choice.capitalized
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: control.choosesJobs ? "clock" : "terminal")
                    .font(.system(size: scaled(14), weight: .medium))
                    .frame(width: 30, height: 30)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("Approval").font(.system(size: scaled(17)))
            }
            if control.choosesJobs {
                jobs
            } else if let description = control.description, !description.isEmpty {
                Text(description).font(.system(size: scaled(18), weight: .semibold))
            }
            if !control.choosesJobs, let command = control.command, !command.isEmpty {
                Text(command)
                    .font(.system(size: scaled(14), design: .monospaced))
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Theme.codeFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .textSelection(.enabled)
            }
            HStack {
                // The other choices let the bot schedule later jobs with no card, so a list offers only these.
                if !control.choosesJobs {
                    Menu {
                        ForEach(control.choices.filter { $0 != "deny" }, id: \.self) { choice in
                            Button(title(for: choice)) { respond(choice) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Needs approval")
                            Image(systemName: "chevron.down").font(.system(size: scaled(11), weight: .semibold))
                        }
                        .font(.system(size: scaled(16)))
                        .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                Button("Deny") {
                    Haptics.tap()
                    respond("deny")
                }
                    .font(.system(size: scaled(16)))
                    .foregroundStyle(Theme.secondary)
                    .padding(.trailing, 8)
                Button {
                    Haptics.card()
                    respond("once")
                } label: {
                    Text(allowTitle)
                        .font(.system(size: scaled(16), weight: .medium))
                        .foregroundStyle(Theme.pillText)
                        .padding(.horizontal, 22)
                        .frame(height: scaledHeight(38))
                        .background(Theme.pill, in: Capsule())
                }
                .disabled(!canAllow)
                .opacity(canAllow ? 1 : 0.4)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Theme.primary)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .padding(.trailing, cardInset)
    }

    @ViewBuilder private var jobs: some View {
        Text(control.jobs.isEmpty ? "Schedule some jobs?" : "Schedule these \(control.jobs.count) jobs?")
            .font(.system(size: scaled(18), weight: .semibold))
        ForEach(control.jobs) { job in
            ProposedJobRow(job: job, isKept: !leftOut.contains(job.index)) {
                Haptics.step()
                toggle(job.index)
            }
        }
        if !control.jobsNote.isEmpty {
            Text(control.jobsNote).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
        }
        if let problem {
            Text(problem).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
        }
    }
}

/// One job on an approval that lists several: tap to leave it out or put it back.
private struct ProposedJobRow: View {
    let job: ProposedJob
    let isKept: Bool
    let toggle: () -> Void
    @State private var showsAll = false

    var body: some View {
        let parts = job.parts
        // About four lines on a phone. The rest is a tap away, since it's all part of what's agreed to.
        let isLong = parts.detail.count > 150 || parts.detail.contains(where: \.isNewline)
        HStack(alignment: .top, spacing: 12) {
            Button(action: toggle) {
                Image(systemName: isKept ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: scaled(22)))
                    .foregroundStyle(isKept ? Theme.primary : Theme.tertiary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Button(action: toggle) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(job.name).font(.system(size: scaled(17), weight: .medium))
                        if let when = parts.when {
                            Text(when).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                        }
                        Text(parts.detail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                            .lineLimit(isLong && !showsAll ? 3 : nil)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(isKept ? .isSelected : [])
                .accessibilityHint(isKept ? "Leaves this job out" : "Puts this job back")
                if isLong {
                    Button(showsAll ? "Show less" : "Show all") { showsAll.toggle() }
                        .font(.system(size: scaled(14), weight: .medium))
                        .accessibilityLabel("\(showsAll ? "Show less" : "Show all") of \(job.name)")
                }
            }
            .opacity(isKept ? 1 : 0.5)
        }
        .buttonStyle(.plain)
    }
}

/// A question from the agent, with lettered options.
struct ClarifyCard: View {
    let control: PendingControl
    let answer: (String) -> Void
    @Environment(\.cardInset) private var cardInset
    @State private var selected: Set<String> = []
    @State private var freeText = ""

    private let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    /// Hermes appends a typing hint meant for text-only chats.
    private var displayQuestion: String {
        (control.question ?? "Hermes has a question")
            .replacing(/\s*Reply "skip" to skip this question\.?\s*$/, with: "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(displayQuestion)
                .font(.system(size: scaled(18), weight: .semibold))
            if control.multiSelect {
                Text("Choose all that apply").foregroundStyle(Theme.secondary)
            }
            ForEach(Array(control.choices.enumerated()), id: \.offset) { index, choice in
                Button {
                    Haptics.step()
                    if control.multiSelect {
                        if !selected.insert(choice).inserted { selected.remove(choice) }
                    } else {
                        answer(choice)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text(String(letters[index % letters.count]))
                            .font(.system(size: scaled(13), weight: .medium))
                            .foregroundStyle(selected.contains(choice) ? Theme.pillText : Theme.secondary)
                            .frame(width: 28, height: 28)
                            .background(selected.contains(choice) ? Theme.pill : Theme.fill,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(choice).font(.system(size: scaled(17))).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if control.choices.isEmpty {
                TextField("Your answer", text: $freeText, axis: .vertical)
                    .padding(12)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if control.multiSelect || control.choices.isEmpty {
                HStack {
                    Spacer()
                    Button {
                        answer(control.choices.isEmpty ? freeText : control.choices.filter(selected.contains).joined(separator: ", "))
                    } label: {
                        Text("Submit")
                            .font(.system(size: scaled(16), weight: .medium))
                            .foregroundStyle(Theme.pillText)
                            .padding(.horizontal, 22)
                            .frame(height: scaledHeight(38))
                            .background(Theme.pill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(control.choices.isEmpty ? freeText.isEmpty : selected.isEmpty)
                }
            }
        }
        .foregroundStyle(Theme.primary)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .padding(.trailing, cardInset)
    }
}

/// The call controls. Faces and a few small words, like the rest of the chat.
struct VoiceBar: View {
    let bot: Bot
    let call: CallSession

    private var status: String {
        call.status == "Speaking" && call.canInterrupt ? "Speaking · tap to talk" : call.status
    }

    private var barColor: Color { call.barColor(for: bot) }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                BotFace(bot: bot, size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(status).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    HStack(spacing: 3) {
                        ForEach(Array(call.waveform.enumerated()), id: \.offset) { _, level in
                            Capsule()
                                .fill(barColor.opacity(level > 0.03 ? 0.9 : 0.3))
                                .frame(width: 3, height: 3 + level * 19)
                        }
                    }
                    .frame(height: 22)
                    .animation(.easeOut(duration: 0.09), value: call.waveform)
                    .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A voice on the Mac or this device can't hear you over itself yet, so a tap stops it and listens.
            .contentShape(Rectangle())
            .onTapGesture { call.interrupt() }
            .accessibilityAction(named: "Interrupt") { call.interrupt() }
            Button { call.toggleMute() } label: {
                Image(systemName: call.isMuted ? "mic.slash" : "mic")
                    .font(.system(size: scaled(19)))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 46, height: 46)
                    .background(Theme.fill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(call.isMuted ? "Unmute" : "Mute")
            // A Mac plays the call wherever its sound already goes.
            if !Device.isMac {
                Button { call.toggleSpeaker() } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: scaled(17)))
                        .foregroundStyle(call.isSpeakerOn ? Theme.pillText : Theme.primary)
                        .frame(width: 46, height: 46)
                        .background(call.isSpeakerOn ? Theme.pill : Theme.fill, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Speaker")
                .accessibilityValue(call.isSpeakerOn ? "On" : "Off")
            }
            Button { call.hangUp() } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: scaled(18)))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Theme.danger, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End call")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glass(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .padding(.horizontal, 16)
    }
}

extension CallSession {
    /// A few words for what the call is doing.
    var status: String {
        switch phase {
        case .connecting: "Connecting"
        case .working: "Working on it"
        default:
            if isMuted { "Muted" } else if isThinking { "Thinking" } else if isUserSpeaking { "Hearing you" }
            else if isAgentSpeaking { "Speaking" } else { "Listening" }
        }
    }

    /// Your voice draws in the text color, and the bot's in its own.
    func barColor(for bot: Bot) -> Color {
        isUserSpeaking ? Theme.primary : AvatarStore.shared.accent(for: bot).fill
    }
}

/// A call, small, at the top of whatever screen you're on, so leaving its chat never hides it. A tap goes back
/// to the chat, and it can be muted or ended from here.
struct CallStrip: View {
    let bot: Bot
    let call: CallSession

    var body: some View {
        HStack(spacing: 8) {
            Button { AppStore.shared.pendingChat = bot } label: {
                HStack(spacing: 10) {
                    BotFace(bot: bot, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(bot.name)
                            .font(.system(size: scaled(14), weight: .medium))
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(call.status)
                            if call.phase != .connecting {
                                Text("·")
                                Text(call.started, style: .timer).monospacedDigit()
                            }
                        }
                        .font(.system(size: scaled(11.5)))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 2) {
                        ForEach(Array(call.waveform.suffix(6).enumerated()), id: \.offset) { _, level in
                            Capsule()
                                .fill(call.barColor(for: bot).opacity(level > 0.03 ? 0.9 : 0.3))
                                .frame(width: 2.5, height: 3 + level * 13)
                        }
                    }
                    .frame(height: 16)
                    .animation(.easeOut(duration: 0.09), value: call.waveform)
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Call with \(bot.name), \(call.status)")
            .accessibilityHint("Goes back to the chat")
            Button { call.toggleMute() } label: {
                Image(systemName: call.isMuted ? "mic.slash" : "mic")
                    .font(.system(size: scaled(15)))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 36, height: 36)
                    .background(Theme.fill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(call.isMuted ? "Unmute" : "Mute")
            Button { call.hangUp() } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: scaled(14)))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Theme.danger, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End call")
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glass(Capsule())
        .padding(.horizontal, Theme.gutter)
    }
}

/// Puts the call strip above a screen while a call runs. The call's own chat has the full bar, so the strip
/// stays out of it, except on a sheet over that chat (`always`).
private struct FollowsCall: ViewModifier {
    var always: Bool
    @State private var call = CallSession.shared

    private var bot: Bot? {
        guard call.isActive, let bot = call.bot, always || call.shownChat != bot.id else { return nil }
        return bot
    }

    // Stacked above the screen rather than a safe-area inset: a NavigationStack inside ignores an inset from
    // outside it, and the strip covered the inbox's buttons and a sheet's Done.
    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if let bot {
                CallStrip(bot: bot, call: call)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            content
        }
        // A sheet keeps its own background behind the strip.
        .background { if !always { Theme.background.ignoresSafeArea() } }
        .animation(.snappy, value: bot?.id)
    }
}

extension View {
    func followsCall(always: Bool = false) -> some View { modifier(FollowsCall(always: always)) }
}
