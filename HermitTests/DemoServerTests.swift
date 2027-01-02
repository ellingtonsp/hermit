import Foundation
import Testing
import UIKit
@testable import Hermit

/// Every route the demo's made-up Mac answers, asked through the real `HermesAPI` and its real decoders.
/// A model that gains a required field, or a fixture that loses one, fails here and not on a reviewer's phone.
@MainActor
@Suite(.serialized) struct DemoServerTests {
    nonisolated static let profiles = ["default", "family", "research", "devops", "product", "marketing"]

    private func api(_ profile: String = "default") -> HermesAPI {
        HermesAPI(baseURL: DemoServer.baseURL, profile: profile, key: "demo")
    }

    init() { DemoServer.reset() }

    @Test func onlyTheDemoAddressIsAnswered() throws {
        #expect(DemoServer.handles(URLRequest(url: URL(string: "https://demo.hermit.invalid/app/health")!)))
        #expect(!DemoServer.handles(URLRequest(url: URL(string: "https://example.com/app/health")!)))
    }

    @Test func theDemoDoesntPretendToMakeABot() async throws {
        do {
            _ = try await api().createBot(name: "Travel", job: "Plan trips.")
            Issue.record("The demo said it made a bot.")
        } catch let error as APIError {
            #expect(error.message == DemoNotice.text)
        }
    }

    @Test func anUnknownReadIsNotFoundAndAnUnknownWriteIsTaken() async throws {
        await #expect(throws: APIError.self) { _ = try await api().macUpdate() }
        do {
            _ = try await api("family").avatar(of: "family")
            Issue.record("An avatar the demo doesn't have was answered.")
        } catch let error as APIError {
            #expect(error.status == 404)
            #expect(error.message == DemoNotice.text)
        }
        try await api().presence(session: "demo-default", visible: true)
        try await api().markInbox(session: "demo-default", unread: false)
        try await api().closeCard(session: "demo-default", card: "1", dismissed: true)
        try await api().saveIntegrations(["calendar": true], changed: ["calendar"])
        try await api().registerDevice(token: "abc", sandbox: true, muted: [])
        try await api().registerLiveActivity(session: "demo-default", token: "abc")
        try await api().saveVoiceKey("")
        try await api().installBridgeUpdate()
        try await api().sendTidingsContext(calendar: nil, reminders: nil)
        try await api().setBarValues(app: "meals", values: ["dinner": "Soup"])
        try await api().saveFace(seed: "demo", kind: "round")
        try await api().saveAvatar(Data([1, 2, 3]))
    }

    @Test func streamsEndWithoutConnecting() async throws {
        var seen = 0
        for try await _ in api().events(run: "demo-run") { seen += 1 }
        for try await _ in api("family").liveEvents(session: "demo-family") { seen += 1 }
        #expect(seen == 0)
    }

    @Test(arguments: profiles)
    func aBotsProfileLoads(profile: String) async throws {
        let api = api(profile)
        let details = try await api.details()
        #expect(details.title?.isEmpty == false)
        #expect(details.description?.isEmpty == false)
        #expect(details.model?.isEmpty == false)
        #expect(details.provider?.isEmpty == false)
        #expect(!details.toolsets.isEmpty)
        #expect(details.skills > 0)
        #expect(details.personality?.isEmpty == false)
        #expect(details.stats.messages > 0)
        #expect(!details.stats.sources.isEmpty)

        let growth = try await api.growth()
        #expect(!growth.events.isEmpty)
        #expect(!growth.topSkills.isEmpty)
        #expect((growth.memory?.percent ?? 0) > 0)

        let memory = try await api.memory()
        #expect(!memory.memory.entries.isEmpty)
        #expect(!memory.user.entries.isEmpty)
        #expect(memory.memory.fraction > 0 && memory.memory.fraction < 1)

        #expect(try await api.jobs().isEmpty == false)
        #expect(try await api.capabilities().model == details.model)
        try await api.health()
    }

    @Test func eachBotIsItsOwn() async throws {
        var titles = Set<String>(), souls = Set<String>()
        for profile in Self.profiles {
            let details = try await api(profile).details()
            titles.insert(details.title ?? "")
            souls.insert(details.personality ?? "")
        }
        #expect(titles.count == Self.profiles.count)
        #expect(souls.count == Self.profiles.count)
        #expect(try await api().details().title == "Chief of Staff")
        // A bot the fixtures don't name still answers.
        #expect(try await api("legal").details().title == "Legal")
        #expect(try await api("legal").botFiles().count == 3)
    }

    @Test func aProfileChangeSticks() async throws {
        let api = api("product")
        try await api.saveProfile(title: "Roadmap", description: "Keeps the plan.")
        try await api.setHidden(true)
        try await api.setVoicePrefs(VoicePrefs(calls: false, shareContext: false))
        let details = try await api.details()
        #expect(details.title == "Roadmap")
        #expect(details.description == "Keeps the plan.")
        let listed = try #require(try await api.bots().first { $0.profile == "product" })
        #expect(listed.title == "Roadmap")
        #expect(listed.hidden == true)
        #expect(listed.voiceCalls == false)
        DemoServer.reset()
        #expect(try await api.details().title == "Product")
    }

    @Test func theBotListMatchesTheDemosBots() async throws {
        let listed = try await api().bots()
        #expect(listed.map(\.profile) == DemoData.bots.filter(\.usesBotChat).map(\.profile))
        #expect(listed.allSatisfy { $0.title?.isEmpty == false })
        #expect(try await api().newBots(have: []).bots.isEmpty)
        #expect(try await api().groups().isEmpty)
        #expect(try await api().inbox([]).count == DemoData.inbox.count)
    }

    @Test(arguments: ["research", "devops"])
    func helpersLoadWithTheirSteps(profile: String) async throws {
        let api = api(profile)
        let jobs = try await api.helperJobs().jobs
        let job = try #require(jobs.first)
        #expect(!job.running)
        #expect(!job.goal.isEmpty)
        #expect(job.tasks.allSatisfy { $0.timeline == nil && $0.summary?.isEmpty == false })
        let detail = try #require(try await api.helperJobs(detail: job.id).jobs.first)
        #expect(detail.tasks.allSatisfy { $0.timeline?.isEmpty == false })
        #expect(try await api.helperJobs(detail: "gone").jobs.isEmpty)
    }

    @Test(arguments: profiles)
    func soulMemoryAndSkillsOpen(profile: String) async throws {
        let api = api(profile)
        let files = try await api.botFiles()
        #expect(files.filter { $0.group != "skill" }.map(\.title) == ["Soul", "About its work", "About you"])
        #expect(files.contains { $0.group == "skill" && $0.subtitle?.isEmpty == false })
        for file in files {
            let content = try await api.botFile(file.path)
            #expect(content.path == file.path)
            #expect(!content.content.isEmpty)
            #expect(!BotFileReading(path: file.path, content: content.content).sections.isEmpty)
        }
        #expect(try await api.skills().count == files.filter { $0.group == "skill" }.count)
    }

    @Test func savingAFileKeepsItAndANewSkillAppears() async throws {
        let api = api("family")
        let soul = try await api.botFile("SOUL.md")
        let saved = try await api.saveBotFile("SOUL.md", content: "Be kind.", version: soul.version)
        #expect(saved != soul.version)
        #expect(try await api.botFile("SOUL.md").content == "Be kind.")
        #expect(try await api.details().personality == "Be kind.")

        let path = "skills/\(SkillWriter.slug("Bedtime Story"))/SKILL.md"
        _ = try await api.saveBotFile(path, content: SkillWriter.document(name: "Bedtime Story", summary: "Tell a short story", steps: "Keep it gentle."),
                                      version: SkillWriter.emptyVersion)
        let added = try #require(try await api.botFiles().first { $0.path == path })
        #expect(added.title == "bedtime-story")
        #expect(added.subtitle == "Tell a short story")
        await #expect(throws: APIError.self) { _ = try await api.botFile("skills/missing/SKILL.md") }
    }

    @Test func routinesReadInWordsAndCanBeChanged() async throws {
        var count = 0
        for profile in Self.profiles {
            for job in try await api(profile).jobs() {
                count += 1
                #expect(job.name?.isEmpty == false)
                #expect(job.prompt?.isEmpty == false)
                // In words, never the cron line itself.
                #expect(job.scheduleWords != nil && job.scheduleWords != job.scheduleText)
                #expect(!job.failed)
                if job.isPaused { #expect(job.nextRun == nil) } else { #expect((job.nextRun ?? .distantPast) > .now) }
            }
        }
        #expect(count >= 4)

        let api = api("family")
        let dinner = try #require(try await api.jobs().first)
        try await api.job(dinner.id, action: "pause")
        #expect(try await api.jobs().first?.isPaused == true)
        try await api.job(dinner.id, action: "resume")
        #expect(try await api.jobs().first?.isPaused == false)
        try await api.job(dinner.id, action: "run")
        try await api.updateJob(dinner.id, name: "Supper plan", schedule: "30 18 * * *", prompt: "Plan supper.")
        let changed = try #require(try await api.jobs().first)
        #expect(changed.name == "Supper plan")
        #expect(changed.scheduleWords?.hasPrefix("Daily at") == true)
        try await api.createJob(name: "Homework check", schedule: "0 16 * * 1-5", prompt: "Ask about homework.")
        #expect(try await api.jobs().count == 2)
        try await api.deleteJob(dinner.id)
        #expect(try await api.jobs().map(\.name) == ["Homework check"])
    }

    @Test func theNextRunFollowsTheSchedule() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        // A Wednesday at noon.
        let now = Date(timeIntervalSince1970: 1_762_948_800)
        func next(_ cron: String) -> DateComponents? {
            DemoServer.nextRun(cron, after: now, calendar: calendar).map { calendar.dateComponents([.weekday, .day, .hour, .minute], from: $0) }
        }
        #expect(next("0 7 * * 1-5")?.weekday == 5)
        #expect(next("0 17 * * 0")?.weekday == 1)
        #expect(next("30 18 * * *")?.hour == 18)
        #expect(next("0 8 1 * *")?.day == 1)
        #expect(next("0 */2 * * *")?.minute == 0)
        #expect(next("every full moon") == nil)
    }

    @Test(arguments: profiles)
    func toolsAndSkillsList(profile: String) async throws {
        let tools = try await api(profile).toolsets()
        #expect(tools.contains { $0.enabled })
        #expect(tools.contains { !$0.enabled })
        #expect(tools.allSatisfy { $0.label?.isEmpty == false && $0.description?.isEmpty == false })
        #expect(try await api(profile).skills().isEmpty == false)
    }

    @Test func connectorsListAddTestAndRemove() async throws {
        let api = api()
        let mine = try await api.connectors()
        #expect(!mine.isEmpty)
        #expect(mine.allSatisfy { $0.summary.hasPrefix("Connected") && !$0.needsSignIn })
        let catalog = try await api.connectorCatalog()
        #expect(catalog.contains { $0.installed })
        let spare = try #require(catalog.first { !$0.installed })
        #expect(!spare.description.isEmpty)

        try await api.addPresetConnector(spare.name)
        #expect(try await api.testConnector(spare.name).ok)
        #expect(try await api.connectors().contains { $0.name == spare.name })
        #expect(try await api.connectorCatalog().first { $0.name == spare.name }?.installed == true)
        try await api.removeConnector(spare.name)
        #expect(try await api.connectors().count == mine.count)

        try await api.addConnector(name: "tracker", url: "https://tracker.example.com/mcp", auth: "header", key: "k")
        #expect(try await api.connectors().contains { $0.name == "tracker" })
        // Signing in needs the service's own page, which a demo doesn't have.
        await #expect(throws: APIError.self) { _ = try await api.startConnectorSignIn("tracker") }
        try await api.finishConnectorSignIn("tracker", session: "s", answer: [:])
        #expect(try await api.pollConnectorSignIn("tracker", session: "s").status == "approved")
        // Each bot has its own.
        #expect(try await self.api("family").connectors().isEmpty)
        #expect(try await self.api("product").connectors().isEmpty == false)
    }

    @Test func usageAddsUpPerBot() async throws {
        for profile in Self.profiles {
            let sessions = try await api(profile).sessions(limit: 200)
            #expect(!sessions.isEmpty)
            #expect(sessions.compactMap(\.estimatedCostUsd).reduce(0, +) > 0)
            #expect(sessions.reduce(0) { $0 + ($1.inputTokens ?? 0) + ($1.outputTokens ?? 0) } > 0)
        }
    }

    @Test func earlierConversationsOpen() async throws {
        let api = api("devops")
        let chat = try await api.botChat()
        #expect(chat.id == "demo-devops")
        #expect(try await api.session(chat.id).title == "Bot Chat")
        let past = try await api.allSessions(limit: 100)
        let first = try #require(past.first)
        #expect(first.title?.isEmpty == false)
        #expect(try await api.session(first.id).id == first.id)
        #expect(try await api.latestSession() != nil)
        let rows = try await api.messages(session: first.id)
        #expect(rows.count >= 2)
        #expect(rows.first?.role == "user")
        #expect(!ChatModel.buildLines(rows).isEmpty)
        #expect(try await api.recentMessages(session: first.id).isEmpty == false)
        #expect(try await api.calls(session: chat.id).isEmpty)
        #expect(try await api.createSession(title: "Side chat").id.hasPrefix("demo-devops-side-"))
        // A bot's own chat is written on the device, so the made-up Mac has no transcript to replace it with.
        await #expect(throws: APIError.self) { _ = try await api.recentMessages(session: chat.id) }
    }

    @Test func achievementsLoad() async throws {
        let list = try await api().achievements()
        #expect(list.totalCount == list.achievements.count)
        #expect(list.unlockedCount == list.achievements.filter { $0.unlocked == true }.count)
        #expect((list.unlockedCount ?? 0) > 3)
        #expect(list.achievements.contains { $0.isSecret })
        #expect(list.achievements.filter { !$0.isSecret }.allSatisfy { $0.name != nil && $0.category != nil })
        #expect(list.achievements.contains { $0.unlocked == false && ($0.progressPct ?? 0) > 0 })
    }

    @Test func theConnectionScreenReadsAsConnected() async throws {
        let api = api()
        try await api.health()
        #expect(await api.bridgeIsMissing() == false)
        let status = try await api.bridgeStatus()
        #expect(status.push)
        #expect(status.hermes?.version?.isEmpty == false)
        #expect(status.hermes?.compatible == true)
        let update = try await api.bridgeUpdate()
        #expect(!update.available)
        #expect(update.installed?.isEmpty == false)
        let voice = try await api.voiceStatus()
        #expect(voice.api.available)
        #expect(!voice.subscription.available && voice.subscription.reason?.isEmpty == false)
        await #expect(throws: APIError.self) {
            _ = try await api.startVoice(offer: "", billing: "api", voice: "marin", instructions: "", context: nil)
        }
    }

    @Test func modelsListAndAChoiceSticks() async throws {
        let api = api("marketing")
        let configured = try await api.configuredModels()
        #expect(configured.count >= 3)
        let options = try await api.modelOptions()
        #expect(options.providers.allSatisfy { $0.authenticated == true && $0.models?.isEmpty == false })
        #expect(options.providers.contains { $0.slug == options.provider && $0.models?.contains(options.model ?? "") == true })
        #expect(Set(options.providers.flatMap { provider in (provider.models ?? []).map { ConfiguredModel(provider: provider.slug, model: $0) } }) == Set(configured))

        let pick = try #require(configured.first { $0.model != options.model })
        let change = try await api.setModel(pick.model, provider: pick.provider, confirm: false)
        #expect(change.confirm == nil && change.failed == nil)
        #expect(try await api.modelOptions().model == pick.model)
        #expect(try await api.details().model == pick.model)

        _ = try await self.api().setDefaultModel("harbor-8b", provider: "local", confirm: false, all: true)
        #expect(try await self.api("family").details().model == "harbor-8b")
        #expect(try await self.api().tidings().defaultModel?.model == "harbor-8b")
    }

    @Test func statusBarsAndMiniApps() async throws {
        let family = api("family")
        var bar = try await family.bar()
        #expect(bar.show)
        #expect(bar.values.count == 3)
        #expect(bar.text?.contains("Sunny") == true)
        #expect(bar.feed?.host.isEmpty == false)
        #expect(BarAndAppsSettingsView.barSummary(bar, loaded: true) == bar.text)

        bar = try await family.changeBar(["hidden": ["weather"]])
        #expect(bar.values.first { $0.key == "weather" }?.hidden == true)
        #expect(bar.text?.contains("Sunny") == false)
        bar = try await family.changeBar(["order": ["dinner", "pickup", "weather"], "hidden": [String]()])
        #expect(bar.values.map(\.key) == ["dinner", "pickup", "weather"])
        bar = try await family.changeBar(["sources": ["app": false]])
        #expect(bar.text?.contains("Tacos") == false)
        bar = try await family.changeBar(["show": false])
        #expect(bar.text == nil)
        #expect(try await family.controls(session: "demo-family").status == nil)

        let apps = try await family.miniApps()
        let app = try #require(apps.first)
        #expect(UIImage(systemName: app.icon ?? "") != nil)
        let opened = try await family.openMiniApp(app.name)
        #expect(opened.title == app.title)
        #expect(DemoServer.handles(URLRequest(url: opened.url)))
        let page = DemoServer.page(for: opened.url)
        #expect(page.contains("window.hermit.send"))
        #expect(page.contains("Tacos"))
        #expect(MiniAppRules.stays(URL(string: "about:blank")!, inside: opened.url.deletingLastPathComponent().absoluteString))

        // A bot with nothing pinned says so, and has no apps.
        let quiet = try await api("marketing").bar()
        #expect(quiet.values.isEmpty && quiet.text == nil)
        #expect(try await api("marketing").miniApps().isEmpty)
    }

    @Test func aChatsControlsCarryItsStatusAndApps() async throws {
        let family = try await api("family").controls(session: "demo-family")
        #expect(!family.running)
        #expect(family.status?.text.contains("Sunny") == true)
        #expect(family.status?.app == "meals")
        #expect(family.apps?.first?.name == "meals")
        #expect((family.context?.percent ?? 0) > 0)
        #expect(family.model?.isEmpty == false)

        // What a chat is waiting on is the demo's own, until it's answered.
        for bot in DemoData.bots {
            let session = try #require(bot.sessionId)
            let api = api(bot.profile)
            let state = try await api.controls(session: session)
            #expect(state.pending.first == DemoData.control(for: bot))
            guard let control = state.pending.first else { continue }
            try await api.respond(session: session, control: control, choice: control.choices.first, answer: nil)
            #expect(try await api.controls(session: session).pending.isEmpty)
        }
    }

    @Test func hermesControlsForAChatAnswer() async throws {
        let api = api("research"), session = "demo-research"
        let commands: SlashCommand.List = try await api.sessionControl("commands", session: session)
        #expect(!commands.commands.isEmpty)
        #expect(commands.commands.allSatisfy { $0.name.hasPrefix("/") && !SlashCommand.hidden.contains($0.name) })
        let reply: SlashReply = try await api.sessionControl("slash", session: session, fields: ["command": "/usage"])
        #expect(reply.output?.isEmpty == false)
        let context: ContextBreakdown = try await api.sessionControl("context", session: session)
        #expect(!context.categories.isEmpty && (context.percent ?? 0) > 0)
        let effort: SessionEdit = try await api.sessionControl("reasoning", session: session, fields: ["effort": "high"])
        #expect(effort.ok == true && effort.confirm_required != true)
        let undo: SessionEdit = try await api.sessionControl("undo", session: session, fields: ["message": 3])
        #expect(undo.ok == true)
        let helpers: LiveHelpers = try await api.sessionControl("helpers", session: session)
        #expect(helpers.helpers.isEmpty)
        let stopped: HelperStopped = try await api.sessionControl("stop_helper", session: session, fields: ["helper": "x"])
        #expect(!stopped.found)
        #expect(try await api.correct(session: session, verb: "steer", text: "Shorter.").status == "queued")
        try await api.stopTurn(session: session)
        #expect(try await api.run("demo-run").isTerminal)
        try await api.stop(run: "demo-run")
        // A message is answered on the device in a demo, so no run starts.
        await #expect(throws: APIError.self) { _ = try await api.startRun(input: "Hello", session: session) }
    }

    @Test func mailAndCalendarAccountsAndLinkRules() async throws {
        let api = api()
        let mail = try await api.mailAccounts()
        #expect(mail.count >= 2)
        #expect(mail.filter(\.default).count == 1)
        let calendars = try await api.calendarAccounts()
        #expect(calendars.count >= 2)
        #expect((mail.map(\.email) + calendars).allSatisfy { $0.hasSuffix("@example.com") })
        let rules = try await api.linkRules()
        let rule = try #require(rules.first)
        #expect(AutoLinks.apply("See NW-204 today", rules: [rule]).contains("](https://tracker.example.com/issue/NW-204)"))
        // Nothing is sent, but neither answer is an error if a card ever asks.
        #expect(try await api.sendMail(["to": "sam@example.com"]).isEmpty == false)
        let invite = try await api.sendInvite(JSONSerialization.data(withJSONObject: ["guests": ["sam@example.com"]]))
        #expect(invite.guests == 1)
    }

    @Test func searchFindsAndMarksTheWords() async throws {
        let hits = try await api().search("contoso")
        #expect(hits.count >= 2)
        #expect(Set(hits.map(\.profile)).count >= 2)
        #expect(hits.allSatisfy { $0.session == "demo-\($0.profile)" && $0.snippet.contains("\u{27e6}") })
        #expect(String(hits[0].highlighted.characters).localizedCaseInsensitiveContains("contoso"))
        #expect(hits == hits.sorted { $0.at > $1.at })
        #expect(try await api().search("zzzz").isEmpty)
    }

    @Test func tidingsIsOnWithVariedCards() async throws {
        let feed = try await api().tidings()
        #expect(feed.on && !feed.running && feed.problem == nil)
        #expect(Set(feed.allowed) == Set(Self.profiles))
        #expect(feed.defaultModel != nil)
        #expect(feed.cards.count >= 5)
        #expect(Set(feed.cards.map(\.kind)) == ["action", "trip", "followup", "headsup", "link"])
        #expect(Set(feed.cards.map(\.id)).count == feed.cards.count)
        let now = Date().timeIntervalSince1970
        #expect(feed.cards.allSatisfy { ($0.at ?? 0) <= now && ($0.at ?? 0) > now - 2 * 86_400 })
        #expect((feed.ran ?? 0) < now)
        #expect(feed.cards.contains { $0.link?.hasPrefix("https://docs.google.com/") == true })
        #expect(feed.cards.contains { $0.place?.isEmpty == false })
        #expect(feed.cards.contains { ($0.from ?? []).count > 1 })
        let asks = feed.cards.compactMap(\.action)
        #expect(!asks.isEmpty)
        #expect(asks.allSatisfy { Self.profiles.contains($0.bot) && !$0.message.isEmpty })
        // What a card opens is a coming event, by its start and name.
        let opens = feed.cards.flatMap { $0.open ?? [] }
        #expect(!opens.isEmpty)
        #expect(opens.allSatisfy { $0.kind == "calendar" && $0.start > .now && !$0.eventName.isEmpty && $0.url != nil })
        // Every source is a bot the demo has, by the name Tidings would use.
        let names = Set(DemoFixtures.profiles.map(\.title))
        #expect(feed.cards.allSatisfy { !($0.from ?? []).isEmpty && ($0.from ?? []).allSatisfy(names.contains) })
    }

    @Test func aClosedCardStaysClosedAndAThumbSticks() async throws {
        let api = api()
        let before = try await api.tidings().cards
        let first = try #require(before.first), second = try #require(before.dropFirst().first)
        let closed = try await api.closeTiding(first.id, done: true)
        #expect(!closed.cards.contains { $0.id == first.id })
        _ = try await api.closeTiding(second.id, done: false)
        #expect(try await api.tidings().cards.count == before.count - 2)

        let third = try #require(try await api.tidings().cards.first)
        var rated = try await api.rateTiding(third.id, rating: "down", note: "Not useful")
        #expect(rated.cards.first { $0.id == third.id }?.rating == "down")
        #expect(try await api.tidings().cards.first { $0.id == third.id }?.note == "Not useful")
        rated = try await api.rateTiding(third.id, rating: nil, note: nil)
        #expect(rated.cards.first { $0.id == third.id }?.rating == nil)
    }

    @Test func tidingsGroupsClearsAndMutes() async throws {
        let api = try api("default")
        let feed = try await api.tidings()
        #expect(feed.layout == "grouped" && feed.clearPast == true)
        let rest = feed.cards.filter { $0.urgent != true && !$0.needsDoing }
        #expect(!rest.isEmpty && rest.allSatisfy { !["action", "followup"].contains($0.kind) })
        let cleared = try await api.closeTidings(rest.map(\.id))
        #expect(cleared.cards.count == feed.cards.count - rest.count)
        let mail = try #require(cleared.cards.first { $0.sender != nil })
        let muted = try await api.muteTidingSender(mail.id)
        #expect(muted.muted == [mail.sender ?? ""] && !muted.cards.contains { $0.id == mail.id })
        let back = try await api.changeTidings(JSONSerialization.data(withJSONObject: ["unmute": mail.sender ?? ""]))
        #expect(back.muted == [])
    }

    @Test func tidingsSettingsStick() async throws {
        let api = api()
        func change(_ fields: [String: Any]) async throws -> Tidings {
            try await api.changeTidings(JSONSerialization.data(withJSONObject: fields))
        }
        var feed = try await change(["kinds": ["action", "link"], "limit": 3, "hours": [7, 20], "guide": "Shorter", "lead": "open"])
        #expect(feed.kinds == ["action", "link"])
        #expect(Set(feed.cards.map(\.kind)) == ["action", "link"])
        #expect(feed.limit == 3 && feed.hours == [7, 20] && feed.guide == "Shorter" && feed.lead == "open")
        feed = try await change(["model": ["model": "fabrikam-flash", "provider": "fabrikam"], "chat": NSNull()])
        #expect(feed.model == ConfiguredModel(provider: "fabrikam", model: "fabrikam-flash"))
        #expect(feed.chat == nil)
        feed = try await change(["model": NSNull(), "allowed": ["family"], "kinds": ["action", "followup", "headsup", "trip", "link"]])
        #expect(feed.model == nil)
        #expect(!feed.cards.isEmpty)
        #expect(feed.cards.allSatisfy { ($0.from ?? []).contains("Family") })
        feed = try await change(["on": false])
        #expect(!feed.on && feed.cards.isEmpty)
        #expect(try await api.tidings().on == false)
    }

    @Test func lookingAgainRunsBrieflyThenBringsSomethingNew() async throws {
        let api = api()
        let before = try await api.tidings()
        let looking = try await api.refreshTidings()
        #expect(looking.running)
        #expect(try await api.tidings().running)
        try await Task.sleep(for: .seconds(4.3))
        let after = try await api.tidings()
        #expect(!after.running)
        #expect((after.ran ?? 0) > (before.ran ?? 0))
        #expect(after.cards.count == before.cards.count + 1)
        #expect(!before.cards.contains { $0.id == after.cards[0].id })
    }

    @Test(arguments: profiles)
    func whereWeLeftOff(profile: String) async throws {
        let recap = try await api(profile).recap(session: "demo-\(profile)")
        let text = try #require(recap.text)
        #expect(text.split(separator: ". ").count >= 2)
        #expect((recap.at ?? 0) > 0)
    }

    @Test func speechFallsBackToThisDevice() async throws {
        let status = try await api().speechStatus()
        #expect(!status.mac.available && !status.openai.available)
        await #expect(throws: APIError.self) { _ = try await api().speech("Hello", voice: "mac") }
    }

    @Test func aDocumentABotMentionsOpens() async throws {
        let (data, name) = try await api("research").file("reports/pricing-brief.md")
        #expect(name == "pricing-brief.md")
        #expect(String(decoding: data, as: UTF8.self).hasPrefix("# Pricing Brief"))
        #expect(try await api().file("tracker.csv").data.count > 20)
        // A picture a bot shows in its reply is a real one, of the size the chat lays out.
        let chart = try await api("research").file("/demo/research/reports/three-year-cost.png").data
        #expect(MediaStore.decode(chart)?.pixels == CGSize(width: 1200, height: 675))
        await #expect(throws: APIError.self) { _ = try await api().file("photo.heic") }
        #expect(try await api().upload(Data([1]), name: "note.txt").hasSuffix("note.txt"))
        #expect(try await api().faces(seed: nil).faces.isEmpty)
        await #expect(throws: APIError.self) { _ = try await api().createGroup(name: "Launch", members: ["product"]) }
    }

    @Test func fixturesAreFiction() throws {
        // Everything the made-up Mac can say, checked for an address that isn't example.com.
        var text = ""
        for profile in DemoFixtures.profiles {
            text += [profile.about, profile.soul, profile.recap].joined(separator: "\n") + profile.notes.joined(separator: "\n")
            text += profile.skills.map(\.document).joined() + profile.past.flatMap(\.turns).joined(separator: "\n")
        }
        text += DemoFixtures.aboutAlex.joined(separator: "\n")
        let mail = text.matches(of: /[A-Za-z0-9._-]+@([A-Za-z0-9.-]+)/).map { String($0.1) }
        #expect(mail.allSatisfy { $0 == "example.com" })
        #expect(text.contains("Alex"))
    }

    @Test func theStoreAnswersFromTheDemo() async throws {
        let store = AppStore.shared
        guard !store.isPaired || store.isDemo else { return }
        store.enterDemo()
        defer { store.disconnect() }
        #expect(store.pairedProfiles == DemoData.bots.map(\.profile).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
        let api = try #require(store.bridgeAPI)
        #expect(api.baseURL == DemoServer.baseURL)
        #expect(store.api(for: "family")?.profile == "family")
        let inbox = store.inbox, bots = store.bots, summaries = store.summaries
        await store.refresh()
        await store.refreshInbox()
        await store.refreshTidings()
        await store.syncFromHermes()
        #expect(store.inbox == inbox && store.bots == bots && store.summaries == summaries)
        #expect(store.loadError == nil)
        #expect(store.tidings?.cards.isEmpty == false)
        #expect(store.tidingsOn)
        store.disconnect()
        #expect(store.tidings == nil && !store.isDemo && store.api(for: "family") == nil)
    }

    @Test func devicesAreListed() async throws {
        let keys = try await api("default").devices()
        #expect(keys.devices.count == 2)
        #expect(keys.devices.first?.this == true)
        #expect(!keys.only)
    }
}
