import SwiftUI

/// A read-only look at what a bot remembers. Hermes keeps two notebooks per bot, each with a size limit.
struct MemoryView: View {
    let bot: Bot
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var memory: BotMemory?
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("\(bot.name)'s Memory").font(.system(size: scaled(19)))
                }
                if let memory {
                    notebook("About its work", memory.memory)
                    notebook("About you", memory.user)
                    Text("Bots keep these short, and tidy them as they fill.")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    NavigationLink("Edit Soul, Memory and Skills") { BotFilesView(bot: bot) }
                        .font(.system(size: scaled(15), weight: .semibold))
                } else if let errorText {
                    Text(errorText).foregroundStyle(Theme.danger)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard let api = store.api(for: bot.profile) else { errorText = BotFilesView.noServer; return }
            do { memory = try await api.memory() }
            catch { errorText = AppStore.friendly(error) }
        }
    }

    private func notebook(_ title: String, _ file: BotMemory.File) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                Spacer()
                Text("\(file.chars.formatted()) of \(file.limit.formatted()) characters")
                    .font(.system(size: scaled(13))).foregroundStyle(file.fraction > 1 ? Theme.danger : Theme.tertiary)
            }
            .padding(.horizontal, 4)
            ProgressView(value: min(file.fraction, 1)).tint(file.fraction >= 0.9 ? Theme.danger : Theme.primary)
            SettingsCard {
                if file.entries.isEmpty {
                    Text("Nothing yet").foregroundStyle(Theme.tertiary).padding(18)
                }
                ForEach(Array(file.entries.enumerated()), id: \.offset) { index, entry in
                    MarkdownText(text: entry).environment(\.fileBot, bot)
                        .font(.system(size: scaled(15)))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if index < file.entries.count - 1 { CardDivider() }
                }
            }
        }
    }
}

/// Hermes' badges, earned from how you use your agents.
struct AchievementsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var list: AchievementList?
    @State private var errorText: String?

    static func color(_ tier: String?) -> Color {
        switch tier {
        case "Copper": Color(red: 0.78, green: 0.47, blue: 0.29)
        case "Silver": Color(red: 0.7, green: 0.72, blue: 0.76)
        case "Gold": Color(red: 0.95, green: 0.74, blue: 0.2)
        case "Diamond": Color(red: 0.45, green: 0.82, blue: 0.95)
        case "Olympian": Color(red: 0.72, green: 0.5, blue: 0.98)
        default: Theme.tertiary
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Achievements").font(.system(size: scaled(19)))
                    Spacer()
                    if let list, let total = list.totalCount {
                        Text("\(list.unlockedCount ?? 0) of \(total)").foregroundStyle(Theme.secondary)
                    }
                }
                if let list {
                    let groups = Dictionary(grouping: list.achievements.filter { !$0.isSecret }, by: { $0.category ?? "Other" })
                    ForEach(groups.keys.sorted(), id: \.self) { category in
                        Text(category).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                            ForEach(groups[category] ?? []) { badge in tile(badge) }
                        }
                    }
                    let secrets = list.achievements.filter(\.isSecret).count
                    if secrets > 0 {
                        Text("\(secrets) secret achievements still hidden").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                    }
                } else if let errorText {
                    Text(errorText).foregroundStyle(Theme.danger)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard let profile = store.pairedProfiles.first else { return }
            do { list = try await store.api(for: profile)?.achievements() }
            catch { errorText = AppStore.friendly(error) }
        }
    }

    private func tile(_ badge: AchievementList.Achievement) -> some View {
        let earned = badge.unlocked == true
        return VStack(spacing: 6) {
            Image(systemName: earned ? "rosette" : "lock.fill")
                .font(.system(size: scaled(26)))
                .foregroundStyle(earned ? Self.color(badge.tier) : Theme.tertiary)
                .frame(height: scaledHeight(32))
            Text(badge.name ?? badge.id).font(.system(size: scaled(13), weight: .medium)).multilineTextAlignment(.center).lineLimit(2)
            Text(earned ? (badge.tier ?? "") : "\(Int(badge.progressPct ?? 0))%")
                .font(.system(size: scaled(11))).foregroundStyle(earned ? Self.color(badge.tier) : Theme.tertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 108)
        .padding(8)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(earned ? 1 : 0.6)
        .accessibilityElement(children: .combine)
        .accessibilityHint(badge.description ?? "")
    }
}

/// A little banner for a badge you just earned. It celebrates, then gets out of the way.
struct UnlockBanner: View {
    let badge: AchievementList.Achievement
    let open: () -> Void
    @State private var cheers = 0

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "rosette").font(.system(size: scaled(20))).foregroundStyle(AchievementsView.color(badge.tier))
                    .symbolEffect(.bounce, value: cheers)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Achievement unlocked").font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                    Text("\(badge.name ?? badge.id) · \(badge.tier ?? "")").font(.system(size: scaled(15), weight: .semibold))
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glass(Capsule())
            .celebrate(cheers, color: AchievementsView.color(badge.tier))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .onAppear {
            Haptics.success()
            cheers += 1
        }
    }
}

/// At the top of a chat, when the bot learned something since you last opened it.
struct SinceLastLooked: View {
    let events: [BotGrowth.Event]
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: scaled(14), weight: .semibold)).foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Since you last looked").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                Text(summary).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 4)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(Theme.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var summary: String {
        let learned = events.filter { $0.kind == "learned" }.map { Growth.readable($0.name) }
        let improved = events.filter { $0.kind != "learned" }.map { Growth.readable($0.name) }
        return [learned.isEmpty ? nil : "Learned \(learned.joined(separator: ", "))",
                improved.isEmpty ? nil : "improved \(improved.joined(separator: ", "))"]
            .compactMap { $0 }.joined(separator: "; ") + "."
    }
}

/// One helper's work, step by step. It refreshes while the helper is still going.
struct HelperJobView: View {
    let bot: Bot
    let jobID: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var job: HelperJobs.Job?
    @State private var missing = false
    @State private var stopping = false
    @State private var stopNote: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Helper").font(.system(size: scaled(19)))
                    Spacer()
                    if let job, job.running, !store.isDemo {
                        Button(stopping ? "Stopping" : "Stop") {
                            stopping = true
                            Task {
                                let stopped = await store.chat(for: bot).stopHelper(jobID)
                                stopNote = stopped ? "Asked it to stop." : "It had already finished, or can't be stopped from here."
                                stopping = false
                            }
                        }
                        .font(.system(size: scaled(14), weight: .semibold))
                        .foregroundStyle(Theme.danger)
                        .disabled(stopping)
                    }
                    if let job {
                        Text(HelperJobs.describe(job.status))
                            .font(.system(size: scaled(13), weight: .semibold))
                            .padding(.horizontal, 10).frame(height: scaledHeight(26))
                            .background(job.running ? Theme.pill : Theme.fill, in: Capsule())
                            .foregroundStyle(job.running ? Theme.pillText : Theme.secondary)
                    }
                }
                if let stopNote { Text(stopNote).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                if let job {
                    if job.running, let now = job.current {
                        // What it's doing this second, so the screen is worth watching.
                        HStack(spacing: 12) {
                            Image(systemName: ActivityIcon.symbol(forTool: now.tool))
                                .font(.system(size: scaled(18), weight: .semibold))
                                .frame(width: 28)
                                .contentTransition(.symbolEffect(.replace))
                                .symbolEffect(.pulse, options: .repeating)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(now.now ?? "Getting started").font(.system(size: scaled(16), weight: .medium)).contentTransition(.opacity)
                                    WorkingDots()
                                }
                                Text(job.progress).font(.system(size: scaled(12)).monospacedDigit()).foregroundStyle(Theme.secondary)
                                    .contentTransition(.numericText())
                            }
                            Spacer(minLength: 6)
                            Text(job.startedAt, style: .timer).font(.system(size: scaled(15), weight: .medium).monospacedDigit())
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .animation(.easeInOut(duration: 0.25), value: now.now)
                    }
                    ForEach(Array(job.tasks.enumerated()), id: \.offset) { index, task in
                        if job.tasks.count > 1 {
                            HStack(spacing: 8) {
                                Text("Part \(index + 1)").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
                                Text(HelperJobs.describe(task.status)).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                            }
                            .padding(.top, index == 0 ? 0 : 8)
                        }
                        Text(task.goal).font(.system(size: scaled(16)))
                        HStack(spacing: 6) {
                            Text("Started \(job.startedAt.formatted(date: .omitted, time: .shortened))")
                            if let seconds = task.seconds {
                                Text("· took \(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))")
                            }
                        }
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                        if let summary = task.summary, !task.isRunning {
                            Text(summary).font(.system(size: scaled(15)))
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        let timeline = task.timeline ?? []
                        VStack(alignment: .leading, spacing: 12) {
                            // Keyed from the start of the log, so a new step slides in at the top and the rest stay put.
                            ForEach(Array(timeline.enumerated().reversed()), id: \.offset) { _, step in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Image(systemName: step.symbol).font(.system(size: scaled(12)))
                                        .foregroundStyle(step.kind == "problem" ? Theme.danger : Theme.tertiary)
                                        .frame(width: 16)
                                    Text(step.text).font(.system(size: scaled(step.kind == "note" ? 15 : 14)))
                                        .foregroundStyle(step.kind == "note" ? Theme.primary : Theme.secondary)
                                    Spacer(minLength: 6)
                                    Text(String(step.at.prefix(5))).font(.system(size: scaled(12))).monospacedDigit().foregroundStyle(Theme.tertiary)
                                }
                                .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .padding(.top, 4)
                        .animation(.snappy, value: timeline.count)
                    }
                } else if missing {
                    Text("Hermes keeps helper logs for a week, so this one is gone.").foregroundStyle(Theme.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            while !Task.isCancelled {
                let found = try? await store.api(for: bot.profile)?.helperJobs(detail: jobID).jobs
                if let found { missing = found.isEmpty }
                job = found?.first ?? job
                guard job?.running == true else { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

/// At the top of a chat while helpers work, and briefly after they finish.
/// Where the bot sent a helper, in the chat's history. Tap to see what it did.
struct HelperRow: View {
    let bot: Bot
    let id: String
    let goal: String
    @State private var showing = false

    var body: some View {
        Button {
            Haptics.step()
            showing = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.2.wave.2").font(.system(size: scaled(12), weight: .semibold))
                Text("Sent a helper: \(HelperJobs.headline(goal))").lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: scaled(10), weight: .semibold))
            }
            .font(.system(size: scaled(13)))
            .foregroundStyle(Theme.tertiary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) { NavigationStack { HelperJobView(bot: bot, jobID: id) }.environment(AppStore.shared) }
    }
}

struct HelperStrip: View {
    let jobs: [HelperJobs.Job]
    let open: (HelperJobs.Job) -> Void
    let dismiss: (HelperJobs.Job) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(jobs) { job in
                Button { open(job) } label: { HelperCard(job: job) { dismiss(job) } }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows what the helper has done")
            }
        }
    }
}

/// One helper at work: what it's doing this moment, what it last said, and how long it's been going.
private struct HelperCard: View {
    let job: HelperJobs.Job
    let dismiss: () -> Void

    var body: some View {
        let task = job.current
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: job.running ? ActivityIcon.symbol(forTool: task?.tool) : "checkmark.circle")
                    .font(.system(size: scaled(15), weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22)
                    .contentTransition(.symbolEffect(.replace))
                    .modifier(Breathing(active: job.running))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(HelperJobs.headline(job.goal)).font(.system(size: scaled(14), weight: .medium)).lineLimit(1)
                    HStack(spacing: 4) {
                        if job.running {
                            Text(task?.now ?? "Getting started").contentTransition(.opacity)
                            WorkingDots()
                        } else {
                            Text("Helper finished")
                        }
                    }
                    .font(.system(size: scaled(12))).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if job.running {
                    Text(job.startedAt, style: .timer)
                        .font(.system(size: scaled(12), weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.tertiary)
                        .accessibilityLabel("Running for")
                }
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(Theme.tertiary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide")
            }
            // Its own words say more than a tool name does, so they get the second line when there are any.
            if job.running, let said = task?.said, !said.isEmpty {
                Text(said)
                    .font(.system(size: scaled(12.5)))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 32)
                    .contentTransition(.opacity)
            }
            if job.running {
                HStack(spacing: 6) {
                    if job.tasks.count > 1 {
                        ForEach(Array(job.tasks.enumerated()), id: \.offset) { _, part in
                            Capsule().fill(part.isRunning ? Theme.fill : Theme.primary).frame(height: 3)
                        }
                    }
                    Text(job.progress).font(.system(size: scaled(11)).monospacedDigit()).foregroundStyle(Theme.tertiary)
                        .contentTransition(.numericText())
                        .fixedSize()
                    if let problems = task?.problems, problems > 0 {
                        Text("· \(problems) snag\(problems == 1 ? "" : "s")").font(.system(size: scaled(11))).foregroundStyle(Theme.tertiary).fixedSize()
                    }
                    if job.tasks.count <= 1 { Spacer(minLength: 0) }
                }
                .padding(.leading, 32)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.easeInOut(duration: 0.25), value: task?.now)
        .animation(.easeInOut(duration: 0.25), value: task?.said)
        .animation(.snappy, value: job.stepCount)
    }
}

/// A phone call in the chat: when and how long, with the transcript a tap away.
struct CallRow: View {
    let record: CallRecord
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 8) {
            Button {
                Haptics.step()
                withAnimation(.snappy(duration: 0.22)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "phone.fill").font(.system(size: scaled(11)))
                    Text("Voice chat · \(record.length)")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: scaled(10), weight: .semibold))
                }
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.tertiary)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Voice chat, \(record.length)")
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(record.lines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(line.who == "you" ? "You" : "Bot")
                                .font(.system(size: scaled(12), weight: .semibold))
                                .foregroundStyle(Theme.tertiary)
                                .frame(width: 30, alignment: .leading)
                            Text(line.text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }
}
