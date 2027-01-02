import SwiftUI

/// What can be open over the list.
enum Stop: Hashable {
    case need(WristSummary.Need)
    case chat(WristSummary.Bot)
}

/// What needs you, then who's working, then your other bots, and always when that was last checked.
struct NowView: View {
    @Environment(PhoneLink.self) private var phone
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Stop] = []
    /// Opened from the watch face to ask the last bot, which isn't open yet.
    @State private var wantsLast = false

    private var isReady: Bool { phone.summary?.state == .ready }
    /// What's open is gone, or became private or hidden.
    private var isWithdrawn: Bool {
        guard let summary = phone.summary, !phone.answering else { return false }
        return path.contains {
            switch $0 {
            case .need(let need): !summary.stillShows(need)
            case .chat(let bot): !summary.offersChat(with: bot.id)
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            // Ages turn over by themselves, and "caught up" stops being said once the check is old.
            TimelineView(.periodic(from: .now, by: 20)) { time in
                list(now: max(time.date, .now))
            }
            .navigationTitle("Hermit")
            .navigationDestination(for: Stop.self) { stop in
                switch stop {
                case .need(let need): NeedView(need: need, isShown: { path.last == stop }, done: { path = [] })
                case .chat(let bot): ChatView(bot: bot, isShown: { path.contains(stop) }).onAppear { phone.lastBot = bot.id }
                }
            }
        }
        .task(id: scenePhase) {
            // Away from the wrist, a request on screen is put away with its words.
            if scenePhase == .background {
                path = []
                wantsLast = false
            }
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await phone.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onChange(of: isReady) { if !isReady { path = [] } }
        .onChange(of: isWithdrawn) { if isWithdrawn { path = [] } }
        // From the watch face: the bot you last talked to, if it may still be.
        .onOpenURL { _ in
            path = []
            wantsLast = true
        }
        // What the watch kept may not list it until the next check.
        .onChange(of: wantsLast ? phone.askable : nil) { _, bot in if let bot { path = [.chat(bot)] } }
        .onChange(of: path) { if !path.isEmpty { wantsLast = false } }
        #if DEBUG
        .onAppear { if let stop = WatchPreview.opens { path = [stop] } }
        #endif
    }

    private func list(now: Date) -> some View {
        let headline = WristHeadline(phone.summary, asking: phone.asking, problem: phone.problem, now: now)
        return List {
            if let unsaid = phone.unsaid {
                Button { phone.unsaid = nil } label: {
                    Label(unsaid, systemImage: "exclamationmark.circle").font(.footnote)
                }
                .accessibilityHint("Clears this note")
            }
            top(headline)
            if isReady, let summary = phone.summary {
                if !summary.needs.isEmpty {
                    Section {
                        ForEach(summary.needs) { need in
                            NavigationLink(value: stop(for: need, in: summary)) { NeedRow(need: need) }
                        }
                        if summary.more > 0 {
                            Text("And \(summary.more) more in Hermit on your iPhone").font(.footnote).foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Needs you")
                            status(headline, now: now).font(.caption2)
                        }
                    }
                }
                if !summary.working.isEmpty {
                    Section {
                        ForEach(summary.working, id: \.id) { bot in
                            if summary.chats { NavigationLink(value: Stop.chat(bot)) { WorkingRow(bot: bot) } } else { WorkingRow(bot: bot) }
                        }
                    } header: {
                        Text(phone.problem == nil && WristHeadline.isFresh(summary.checked, now: now) ? "Working" : "Was working")
                    }
                }
            }
            if isReady, let others = phone.summary?.others, !others.isEmpty {
                Section("Chat") {
                    ForEach(others, id: \.id) { bot in
                        NavigationLink(value: Stop.chat(bot)) {
                            HStack(spacing: 9) {
                                WristBotFace(bot: bot, size: 26)
                                Text(bot.name).lineLimit(2)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            foot(headline, now: now)
        }
        .refreshable { await phone.refresh() }
    }

    /// A question is answered in its chat. An approval has a screen of its own.
    private func stop(for need: WristSummary.Need, in summary: WristSummary) -> Stop {
        guard need.kind != "approval", !need.isPrivate, let bot = need.bot, summary.offersChat(with: bot.id) else { return .need(need) }
        return .chat(bot)
    }

    @ViewBuilder
    private func top(_ headline: WristHeadline) -> some View {
        switch headline {
        case .waiting: EmptyView()
        case .caughtUp: Notice(title: "You're caught up", mark: .hermit)
        case .checking: Notice(title: "Checking…", mark: .progress)
        case .partly: Notice(title: "Nothing from the bots that answered", mark: .symbol("circle.dotted"))
        case .nothingThen: Notice(title: "Nothing was waiting then", mark: .symbol("clock"))
        case .locked:
            Notice(title: "Hermit is locked", detail: "With its lock on, Hermit shows nothing here.", mark: .symbol("lock.fill"))
        case .unpaired:
            Notice(title: "Not connected", detail: "Open Hermit on your iPhone to connect it to Hermes.", mark: .symbol("iphone"))
        case .signedOut:
            Notice(title: "Sign in again", detail: "Open Hermit on your iPhone to reconnect to Hermes.", mark: .symbol("person.crop.circle.badge.exclamationmark"))
        case .unknown(let problem):
            Notice(title: problem.words, detail: problem == .phone ? "Bring it closer, then check again." : nil,
                   mark: .symbol(problem == .hermes ? "desktopcomputer.trianglebadge.exclamationmark" : "iphone.slash"))
        }
    }

    /// How much the screen can be trusted: when Hermes was asked, and what that check missed.
    @ViewBuilder
    private func status(_ headline: WristHeadline, now: Date) -> some View {
        if let problem = phone.problem, headline != .unknown(problem) {
            Label(problem.words, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
        }
        if let missed = phone.summary?.missed, missed > 0 {
            Label(WristWords.missed(missed), systemImage: "exclamationmark.circle").foregroundStyle(.orange)
        }
        Text(WristWords.checked(phone.summary?.checked, now: now)).foregroundStyle(.secondary)
    }

    private func foot(_ headline: WristHeadline, now: Date) -> some View {
        VStack(spacing: 3) {
            if isReady, phone.summary?.count == 0 { status(headline, now: now) }
            if isReady, phone.summary?.isDemo == true { Text("Demo").foregroundStyle(.secondary) }
            Button { Task { await phone.refresh() } } label: {
                if phone.asking, headline != .checking { ProgressView().frame(height: 20) } else { Text("Check again") }
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .disabled(phone.asking)
            .padding(.top, 4)
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }
}

private struct Notice: View {
    enum Mark: Equatable { case hermit, progress, symbol(String) }

    let title: String
    var detail: String?
    let mark: Mark
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var arrived = false

    var body: some View {
        VStack(spacing: 8) {
            Group {
                switch mark {
                case .hermit:
                    Image("HermitMark").resizable().scaledToFit().frame(width: 58, height: 58).foregroundStyle(.mint)
                        // It settles into its shell.
                        .rotationEffect(.degrees(arrived || still ? 0 : -14), anchor: .bottom)
                        .onAppear { withAnimation(.spring(duration: 0.7, bounce: 0.5)) { arrived = true } }
                case .progress: ProgressView().frame(height: 40)
                case .symbol(let name): Image(systemName: name).font(.system(size: 30)).foregroundStyle(.secondary).frame(height: 40)
                }
            }
            .accessibilityHidden(true)
            Text(title).font(.headline)
            if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .combine)
    }
}

private struct NeedRow: View {
    let need: WristSummary.Need

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            WristBotFace(bot: need.bot)
            VStack(alignment: .leading, spacing: 1) {
                Text(need.name).font(.headline).lineLimit(2)
                Text(need.line).font(.footnote).foregroundStyle(.secondary).lineLimit(3).privacySensitive()
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct WorkingRow: View {
    let bot: WristSummary.Bot
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        HStack(spacing: 9) {
            WristBotFace(bot: bot, size: 26)
            Text(bot.name).font(.body).lineLimit(2)
            Spacer(minLength: 0)
            Image(systemName: "ellipsis").foregroundStyle(Color(hex: bot.colorHex))
                .symbolEffect(.variableColor.iterative, isActive: !still && !dimmed)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bot.name) is working")
    }
}
