import UserNotifications
import Foundation
import Observation

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    private(set) var serverURL: String
    private(set) var bots: [Bot] = []
    private(set) var summaries: [UUID: BotSummary] = [:]
    /// What working bots are doing, and summaries of long replies, for the inbox rows.
    let rowLines = RowLines()
    /// What the Apple Watch is told, and whether there is one.
    let wrist = WatchRelay()
    /// Who can be called and what the call may know, by profile. The Mac holds the real setting and enforces it.
    private(set) var voicePrefs: [String: VoicePrefs] = [:]
    /// Bots whose suggested messages are switched off.
    private(set) var nextMessageOff: Set<String> = []
    var userName: String { didSet { if !isDemo { defaults.set(userName, forKey: "userName") } } }
    @ObservationIgnored private var nameBeforeDemo: String?
    @ObservationIgnored private var tidingsBeforeDemo: Bool?
    var loadError: String?
    private(set) var isDemo = false
    /// Paired with an API key on a Mac where Hermit's setup never ran.
    private(set) var bridgeMissing = false
    @ObservationIgnored private var askedPlatform = false
    /// Each bot's connectors and the sites they live at, kept between launches. See `ConnectorSites`.
    var connectorSites = UserDefaults.standard.dictionary(forKey: "connectorSites") as? [String: [String: String]] ?? [:]
    @ObservationIgnored var connectorSitesAsked: Date?
    /// Bots that exist on the Mac without Hermit's plugin, so they chat but send no cards or notifications.
    private(set) var botsNeedingSetup: [String] = []
    private(set) var groups: [GroupRoom] = []
    /// What the Mac knows about each chat, by session.
    private(set) var inbox: [String: InboxState] = [:]
    private(set) var groupPrefs: [String: GroupPrefs] = [:]
    /// Names for every Hermes bot, including ones not paired on this phone.
    private(set) var botNames: [String: String] = [:]
    /// The chat a tapped notification, a card or the call strip asks for, cleared once it opens. See `ChatOpening`.
    var pendingOpen: ChatOpening?
    /// A screen a tapped notification asks for, such as "watch-guide" when a bot proposes a line for it.
    var pendingScreen: String?
    /// New Project was chosen from a menu, for Projects to start once it's showing.
    var startsProject = false
    /// Text to leave in the composer of that bot's chat, for the user to read and send.
    var pendingDraft: PendingAsk?
    /// Set by the Mac's Settings menu item, and cleared once Settings is showing.
    var wantsSettings = false
    /// Whether Tidings is switched on, as the Mac last said. Kept so the feed's button is there at launch.
    /// On unless switched off: before any bot is chosen it only shows tips, and runs nothing.
    var tidingsOn = UserDefaults.standard.object(forKey: "tidingsOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(tidingsOn, forKey: "tidingsOn") }
    }
    /// The feed as the Mac last gave it.
    private(set) var tidings: Tidings?
    /// When the feed was last opened here, so its button can show there's something new.
    var tidingsSeen = UserDefaults.standard.double(forKey: "tidingsSeen") {
        didSet { UserDefaults.standard.set(tidingsSeen, forKey: "tidingsSeen") }
    }
    var tidingsHasNews: Bool { tidings?.cards.contains { ($0.at ?? 0) > tidingsSeen } ?? false }

    var bridgeAPI: HermesAPI? { pairedProfiles.lazy.compactMap { self.api(for: $0) }.first }

    /// The plugin on the Mac and the one published, as last checked. Nil until the Mac has answered.
    private(set) var pluginUpdate: HermesAPI.BridgeUpdate?
    /// Closed on the inbox, until the app next starts.
    var pluginUpdateClosed = false
    /// Set once a bridge that doesn't wait has been asked to update, so the inbox can say bots are restarting.
    private(set) var pluginUpdating = false
    /// Why the last tap on Update or Cancel didn't work, until things change.
    private(set) var pluginProblem: String?
    private(set) var pluginSending = false
    /// Since when the computer hasn't answered, while an update is being followed.
    private(set) var pluginLost: Date?
    @ObservationIgnored private var pluginChecked = Date.distantPast
    /// Goes up with each tap, so a look that began before it doesn't bring back how things were.
    @ObservationIgnored private var pluginTurn = 0
    @ObservationIgnored private var pluginFollow: Task<Void, Never>?
    /// Whether the inbox's one offer to set Tidings up has been answered or closed.
    var tidingsOfferSeen = UserDefaults.standard.bool(forKey: HomeNotices.tidingsOfferKey) {
        didSet { UserDefaults.standard.set(tidingsOfferSeen, forKey: HomeNotices.tidingsOfferKey) }
    }

    func refreshPluginUpdate(now: Bool = false) async {
        #if DEBUG
        // For looking at the inbox's notice without publishing a plugin to see it.
        if let fake = ProcessInfo.processInfo.environment["HERMES_PLUGIN_UPDATE"] {
            pluginUpdate = .init(installed: "0.33.1", latest: "0.33.2", available: fake != "current", canUpdate: fake != "manual",
                                 auto: fake == "old" ? nil : fake == "auto" || fake == "failed", failed: fake == "failed", waits: fake != "old",
                                 request: fake == "waiting" ? .init(stage: "waiting", bots: [.init(profile: "research", name: "Research Lead")]) : nil)
            return
        }
        #endif
        guard !isDemo, now || Date.now.timeIntervalSince(pluginChecked) >= HomeNotices.updateCheckEvery else { return }
        await once("plugin") {
            let turn = self.pluginTurn
            guard let api = self.bridgeAPI else { return }
            let latest = try? await api.bridgeUpdate()
            guard turn == self.pluginTurn else { return }
            guard let latest else {
                if self.pluginUpdate?.request?.going == true { self.pluginLost = self.pluginLost ?? .now }
                return
            }
            self.take(latest)
        }
    }

    private func take(_ latest: HermesAPI.BridgeUpdate) {
        pluginChecked = .now
        pluginLost = nil
        if latest.request?.stage != pluginUpdate?.request?.stage { pluginProblem = nil }
        pluginUpdate = latest
        if !latest.available { pluginUpdating = false }
        followPluginUpdate()
    }

    /// Asks the computer to update the plugin and restart its bots once nothing is running, or takes that back. An older bridge
    /// starts at once. The bridge restarts last, so the answer to "is it done" comes from asking again once it's back.
    func installPluginUpdate(cancel: Bool = false) async {
        guard let api = bridgeAPI, !pluginSending else { return }
        pluginSending = true
        defer { pluginSending = false }
        pluginProblem = nil
        pluginTurn += 1
        let turn = pluginTurn
        do {
            let request = try await api.installBridgeUpdate(cancel: cancel)
            guard turn == pluginTurn else { return }
            pluginTurn += 1
            if let request {
                pluginUpdate?.request = request
                pluginLost = nil
                followPluginUpdate()
            } else if !cancel {
                pluginUpdating = true
                Task {
                    for _ in 0..<6 where pluginUpdating {
                        try? await Task.sleep(for: .seconds(30))
                        await refreshPluginUpdate(now: true)
                    }
                    pluginUpdating = false
                }
            }
        } catch {
            guard turn == pluginTurn else { return }
            pluginTurn += 1
            // The answer can be lost when the request wasn't, so how things stand decides whether it worked.
            if let latest = try? await api.bridgeUpdate() {
                take(latest)
                if latest.waits == true, latest.request?.going == !cancel { return }
            }
            pluginProblem = Self.friendly(error)
        }
    }

    /// Looks every few seconds until an update that's waiting or restarting has ended, whichever screen is open.
    private func followPluginUpdate() {
        guard pluginFollow == nil, pluginUpdate?.request?.going == true else { return }
        pluginFollow = Task {
            while pluginUpdate?.request?.going == true {
                do { try await Task.sleep(for: .seconds(pluginLost == nil ? 3 : 10)) } catch { return }
                await refreshPluginUpdate(now: true)
            }
            pluginFollow = nil
        }
    }

    /// How an update that was asked for is going or went, for Settings and the inbox. Nil when there's nothing to say.
    var pluginProgress: String? {
        if pluginUpdating, pluginUpdate?.request?.going != true { return "Updating. Bots will be back in a minute or two." }
        guard let request = pluginUpdate?.request else { return nil }
        // While everything restarts nothing answers for a minute, which is as it should be.
        if let pluginLost, request.waiting || Date.now.timeIntervalSince(pluginLost) > 300 {
            return "Hermit can't see how the update is going. Your bots may be restarting. It's still looking."
        }
        return request.line { bot in
            bots.first { $0.profile == bot.profile && $0.followsBotChat }?.name ?? bot.name ?? Bot.displayName(for: bot.profile)
        }
    }

    /// The inbox's summary, as the Mac last had it. Nil with an older bridge, which leaves Home as it was.
    private(set) var overview: InboxOverview?

    func refreshOverview() async {
        await once("overview") {
            guard let api = self.bridgeAPI, let latest = try? await api.overview() else { return }
            self.take(latest)
        }
    }

    func take(_ latest: InboxOverview) {
        if overview != latest { overview = latest }
    }

    /// A Mac whose bridge is older than Tidings answers "not found", which leaves things as they were.
    /// Home and the open feed both poll this, so overlapping calls share one request.
    func refreshTidings() async {
        await once("tidings") {
            guard let api = self.bridgeAPI, let latest = try? await api.tidings() else { return }
            self.take(latest)
            await self.sendTidingsContext()
            await self.sendDeviceData()
        }
    }

    func take(_ latest: Tidings) {
        // An equal feed is already skipped by Observation, but the switch's didSet would still save it.
        if tidings != latest { tidings = latest }
        if tidingsOn != latest.on { tidingsOn = latest.on }
    }

    private var tidingsContextSent = Date.distantPast

    /// Sends Calendar and Reminders to the Mac for Tidings, when both its switch and this device's own
    /// integration switch are on. At most every half hour, unless a switch just changed.
    func sendTidingsContext(now: Bool = false) async {
        guard !isDemo, let api = bridgeAPI, let tidings, tidings.on, tidings.calendar || tidings.reminders else { return }
        guard now || Date().timeIntervalSince(tidingsContextSent) > 1800 else { return }
        tidingsContextSent = Date()
        let events = tidings.calendar && Integrations.isOn(Integrations.calendar) && AppleItems.shared.canReadCalendar
            ? await AppleItems.comingEvents() : nil
        let reminders = tidings.reminders && Integrations.isOn(Integrations.reminders) && AppleItems.shared.hasAccess(.reminder)
            ? await AppleItems.shared.openReminders() : nil
        // A source Tidings reads that this device no longer shares: its own switch is off, or access is gone.
        let withdrawn = (tidings.calendar && events == nil ? ["calendar"] : []) + (tidings.reminders && reminders == nil ? ["reminders"] : [])
        try? await api.sendTidingsContext(calendar: events, reminders: reminders, withdrawn: withdrawn)
    }

    @ObservationIgnored private var healthSent = Date.distantPast
    private static let deviceSourcesKey = "deviceSources.on"
    private static let deviceSharedKey = "deviceSources.shared"

    /// Which of Health and Places are on in Watching, as the Mac last said. Nothing is read or sent for one
    /// that's off there.
    static var deviceSourcesOn: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: deviceSourcesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: deviceSourcesKey) }
    }

    /// Sends Health's summary and Places events to the Mac, for the sources on in Watching and on this device.
    /// Health at most every half hour unless `now`; Places events whenever any wait. A source this device used to
    /// share and doesn't now is taken back, and only what this device sent.
    func sendDeviceData(now: Bool = false) async {
        guard !isDemo, hasDeviceKey, let api = bridgeAPI else { return }
        let on = Self.deviceSourcesOn
        let healthHere = HealthSummary.isAvailable && Integrations.isOn(Integrations.health, default: false)
        let placesHere = Places.isAvailable && Integrations.isOn(Integrations.places, default: false)
        let shared = Set(UserDefaults.standard.stringArray(forKey: Self.deviceSharedKey) ?? [])
        var withdrawn: [String] = []
        if shared.contains("health"), !(healthHere && on.contains("health")) { withdrawn.append("health") }
        if shared.contains("location"), !(placesHere && on.contains("location")) { withdrawn.append("location") }

        var health: [String]?
        if healthHere, on.contains("health"), now || Date().timeIntervalSince(healthSent) > 1800 {
            healthSent = Date()
            let lines = await HealthSummary.shared.lines()
            if !lines.isEmpty { health = lines }
        }
        var places: [String: Any]?
        let events = Places.shared.pending
        if placesHere, on.contains("location"), now || !events.isEmpty {
            places = ["saved": Places.shared.saved.map(\.name),
                      "events": events.map { ["at": $0.at.timeIntervalSince1970, "place": $0.place, "kind": $0.kind] }]
        }
        guard health != nil || places != nil || !withdrawn.isEmpty || now else { return }
        guard let answer = try? await api.sendDeviceData(health: health, places: places, withdrawn: withdrawn) else { return }
        Self.deviceSourcesOn = Set(answer)
        if places != nil { Places.shared.sent(events) }
        var nowShared = shared.subtracting(withdrawn)
        if health != nil { nowShared.insert("health") }
        if places != nil { nowShared.insert("location") }
        UserDefaults.standard.set(Array(nowShared).sorted(), forKey: Self.deviceSharedKey)
        // A source switched on from another device: this one only just learned, so it sends now.
        if !now, Set(answer) != on { await sendDeviceData(now: true) }
    }

    /// Starts what Health and Places need in the background, or stops it. At launch and when a switch changes.
    func startDeviceSources() async {
        if Integrations.isOn(Integrations.health, default: false), HealthSummary.isAvailable {
            HealthSummary.shared.observe { [weak self] in await self?.sendDeviceData(now: true) }
        } else {
            HealthSummary.shared.stopObserving()
        }
        Places.shared.onEvent = { [weak self] in await self?.sendDeviceData() }
        if Integrations.isOn(Integrations.places, default: false) {
            Places.shared.refreshAuthorization()
            await Places.shared.start()
        } else {
            await Places.shared.stop()
        }
    }
    /// A message to scroll to once its chat opens, from search.
    var pendingJump: Jump?

    /// A message to scroll to once its chat opens. One from search may be older than what's loaded, so the
    /// chat fetches back to it, starting `newer` messages from the end when the Mac says.
    struct Jump: Equatable {
        let profile: String
        let message: String
        var search = false
        var newer: Int?
    }
    /// From a Tidings card: quoted above the composer once that bot's chat is open.
    var pendingQuote: PendingAsk?
    /// From the Ask Bot shortcut: sent once that bot's chat is open.
    var pendingAsk: PendingAsk?
    /// From the Call Bot shortcut: the bot to call once its chat is open and loaded.
    var pendingCall: String?
    /// From a widget or a control: the bot to start dictating to once its chat is open and loaded.
    var pendingDictation: String?
    /// Both, for a view that watches for either.
    var pendingStart: [String?] { [pendingCall, pendingDictation] }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var chats: [UUID: ChatModel] = [:]

    init() {
        serverURL = defaults.string(forKey: "serverURL") ?? ""
        userName = defaults.string(forKey: "userName") ?? "You"
        if let data = defaults.data(forKey: "bots"), let saved = try? JSONDecoder().decode([Bot].self, from: data) {
            bots = saved
        }
        // Last known previews, so Home is complete the moment it opens.
        if let data = defaults.data(forKey: "summaries"),
           let saved = try? JSONDecoder().decode([UUID: BotSummary].self, from: data) {
            summaries = saved
        }
        #if DEBUG
        applyLaunchOverrides()
        #endif
        moveKeysToSharedKeychain()
        mirrorForShareExtension()
    }

    /// Keys saved by earlier builds live where the share extension can't read them.
    private func moveKeysToSharedKeychain() {
        guard !defaults.bool(forKey: "keysShared") else { return }
        for profile in pairedProfiles {
            if let key = Keychain.read(account: profile) { Keychain.save(key, account: profile) }
        }
        defaults.set(true, forKey: "keysShared")
    }

    /// The share extension is a separate process, so it reads this small copy of the bot list. Written only
    /// when it changes, since opening the app group's defaults means looking up its container each time.
    private func mirrorForShareExtension() {
        let list = bots.filter(\.usesBotChat).map { ["profile": $0.profile, "name": $0.name, "session": $0.sessionId ?? ""] }
        if let mirrored, mirrored.url == serverURL, mirrored.bots == list { return }
        let shared = UserDefaults(suiteName: AppIdentity.group)
        shared?.set(serverURL, forKey: "serverURL")
        shared?.set(list, forKey: "bots")
        mirrored = (serverURL, list)
    }

    @ObservationIgnored private var mirrored: (url: String, bots: [[String: String]])?

    /// A bot's friendly name from a handle like `marketing` or `@hermes`.
    func displayName(handle: String) -> String {
        let profile = Self.profile(handle: handle)
        let here = bots.filter { $0.profile == profile }
        // Its main chat's name, since a side chat is named for its topic.
        return botNames[profile] ?? (here.first(where: \.usesBotChat) ?? here.first)?.name ?? Bot.displayName(for: profile)
    }

    /// Each bot once, however many chats it has. `also` are bots the computer names that may not be on this device, so
    /// what they were allowed can still be taken away here.
    func profiles(also named: [String]) -> [String] {
        var seen = Set<String>()
        return (bots.map(\.profile) + named.sorted()).filter { seen.insert($0).inserted }
    }

    /// Under a bot in such a list, when its chats aren't on this device.
    func absence(of profile: String) -> String? {
        bots.contains { $0.profile == profile } ? nil : "Not on this \(Device.name)"
    }

    nonisolated static func profile(handle: String) -> String {
        let clean = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@ ")).lowercased()
        return clean == "hermes" ? "default" : clean
    }

    var isPaired: Bool { isDemo || (!serverURL.isEmpty && !bots.isEmpty) }
    var pairedProfiles: [String] {
        var seen = Set<String>()
        return bots.map(\.profile).filter { seen.insert($0).inserted }
    }

    /// Pinned first, then most recent conversation, like a messages inbox.
    var sortedBots: [Bot] {
        bots.enumerated().sorted { lhs, rhs in
            let leftPinned = lhs.element.pinned == true, rightPinned = rhs.element.pinned == true
            if leftPinned != rightPinned { return leftPinned }
            let left = summaries[lhs.element.id]?.date ?? .distantPast
            let right = summaries[rhs.element.id]?.date ?? .distantPast
            return left == right ? lhs.offset < rhs.offset : left > right
        }.map(\.element)
    }

    func api(for profile: String) -> HermesAPI? {
        // The demo's made-up Mac, which `HermesAPI` answers from without connecting to anything.
        if isDemo { return HermesAPI(baseURL: DemoServer.baseURL, profile: profile, key: "demo") }
        guard let url = URL(string: serverURL) else { return nil }
        // A key of this device's own opens every bot, through the bridge. Without one, each bot has its own.
        if let device = Keychain.deviceKey { return HermesAPI(baseURL: url, profile: profile, key: device, viaBridge: true) }
        guard let key = Keychain.read(account: profile) else { return nil }
        return HermesAPI(baseURL: url, profile: profile, key: key)
    }

    /// True when this device holds a key of its own and no profile keys.
    var hasDeviceKey: Bool { !isDemo && Keychain.deviceKey != nil }

    /// Trades the profile keys this device holds for a key of its own, for a device paired before there
    /// were such keys. The old keys go only once the new one has been shown to work.
    func adoptDeviceKey() async throws {
        guard !adopting, !hasDeviceKey, let api = bridgeAPI, let url = URL(string: serverURL) else { return }
        adopting = true
        defer { adopting = false }
        let server = serverURL
        let made = try await api.enrollDevice(name: Device.label)
        guard let token = made.token else { throw APIError(status: 0, message: "Your \(Host.name) didn't hand over a key. Update Hermit's setup there.") }
        // Given back with the new key itself if it isn't kept: a shared one can't remove a device.
        let new = HermesAPI(baseURL: url, profile: api.profile, key: token, viaBridge: true)
        do {
            // Any bot will do: one that's stopped says nothing about the key.
            var failure: Error?
            for profile in pairedProfiles {
                do {
                    try await HermesAPI(baseURL: url, profile: profile, key: token, viaBridge: true).health()
                    failure = nil
                    break
                } catch { failure = error }
            }
            if let failure { throw failure }
        } catch {
            // Left as it was. The key that was made is taken away again, since nothing will ever use it.
            if let device = made.device { _ = try? await new.revokeDevice(device) }
            throw error
        }
        // Paired elsewhere or disconnected meanwhile, so this key is for a server that's been left.
        guard serverURL == server, !hasDeviceKey, !isDemo else {
            if let device = made.device { _ = try? await new.revokeDevice(device) }
            return
        }
        guard Keychain.save(token, account: Keychain.deviceAccount) else {
            throw APIError(status: 0, message: "Couldn't save this device's key to the Keychain")
        }
        defaults.set(made.device, forKey: "deviceKeyID")
        pairedProfiles.forEach { Keychain.delete(account: $0) }
        mirrorForShareExtension()
        // Registered again with the new key, so removing this device ends its notifications too.
        await syncDevice()
    }

    @ObservationIgnored private var adopting = false
    /// Set when the computer refuses the shared keys and this device has no other, so it has to be paired again.
    @ObservationIgnored private(set) var needsPairingAgain = false
    private static let ownKeyTried = "ownKeyTriedAt"

    /// Moves a device paired before device keys to one of its own, without anyone asking. Quiet when it can't:
    /// the shared keys still work, and it's tried again a day later.
    func moveToOwnKey() async {
        guard !isDemo, isPaired, !hasDeviceKey, let api = bridgeAPI,
              Date.now.timeIntervalSince1970 - defaults.double(forKey: Self.ownKeyTried) > 86_400 else { return }
        #if DEBUG
        // A debug launch given a key is a test on someone's real computer, which shouldn't gain a device from it.
        if ProcessInfo.processInfo.environment["HERMES_KEY"] != nil, ProcessInfo.processInfo.environment["HERMES_OWN_KEY"] == nil { return }
        #endif
        do {
            // Asked first, so a computer that can't be reached or is too old is found out before a key is made.
            _ = try await api.devices()
        } catch {
            if (error as? APIError)?.code == "own_key_needed" {
                needsPairingAgain = true
                loadError = Self.pairAgain
            }
            return
        }
        defaults.set(Date.now.timeIntervalSince1970, forKey: Self.ownKeyTried)
        try? await adoptDeviceKey()
    }

    private static var pairAgain: String {
        "Your \(Host.name) only takes devices with a key of their own. Pair this \(Device.name) again in Settings."
    }

    /// True when this profile's Bot Chat is on screen, so its notifications can stay quiet.
    func isViewing(profile: String) -> Bool {
        chats.values.contains { $0.bot.profile == profile && $0.bot.followsBotChat && $0.isVisible }
    }

    func chat(for bot: Bot) -> ChatModel {
        if let chat = chats[bot.id] { return chat }
        let chat = ChatModel(bot: bot, store: self)
        chats[bot.id] = chat
        return chat
    }

    /// Checks each bot before saving, so a bad key fails here and not in a chat. Bots that answer are
    /// paired even if others don't, so one that's down can't block the rest.
    ///
    /// `settling` is for straight after setup, when Hermes is restarting: the keys are already in hand and
    /// the code is spent, so it keeps trying for a minute instead of failing on the first refusal.
    func pair(_ code: PairingCode, settling: Bool = false, approvedHTTPOrigin: String? = nil) async throws {
        let url = try ServerAddress.validate(code.url, approvedHTTPOrigin: approvedHTTPOrigin)
        let token = code.token
        let (ready, failure) = await Self.answering(code.bots, at: url, for: settling ? 60 : 0) { entry in
            // With a key of the device's own, each bot is reached through the bridge.
            guard let key = token ?? entry.key else { throw APIError(status: 0, message: "Setup didn't hand over a key for \(entry.profile).") }
            try await HermesAPI(baseURL: url, profile: entry.profile, key: key, viaBridge: token != nil).health()
        }
        guard !ready.isEmpty else {
            throw failure ?? APIError(status: 0, message: "Setup didn't hand over any bots. Ask your bot to run Hermit's setup again.")
        }
        let device = code.device
        let code = PairingCode(url: code.url, bots: ready)
        let first = isDemo || !isPaired
        if isDemo { disconnect() }
        // A yes given in the demo, which closing the app there leaves behind, isn't one for this computer.
        if first { defaults.removeObject(forKey: WatchRelay.approvesKey) }
        let moved = !serverURL.isEmpty && !Self.isSameServer(serverURL, url)
        let held = hasDeviceKey ? bridgeAPI : nil, heldID = defaults.string(forKey: "deviceKeyID")
        // This device's own key is used before any profile key, so one from an earlier pairing stays only if
        // it's for this server and still works there. It's never tried on another server. It stays over a new one
        // too: what this device was allowed goes with the key, and it opens every bot the new one does.
        var keepsDeviceKey = false
        if !moved, let key = Keychain.deviceKey, let first = code.bots.first {
            keepsDeviceKey = await Self.stillWorks(HermesAPI(baseURL: url, profile: first.profile, key: key, viaBridge: true))
        }
        if let token, keepsDeviceKey {
            // The new one is given back with itself. If that fails, an unused entry stays under Devices, to remove by hand.
            if let device, device != heldID {
                let new = HermesAPI(baseURL: url, profile: code.bots[0].profile, key: token, viaBridge: true)
                Task { _ = try? await new.revokeDevice(device) }
            }
        } else if let token {
            guard Keychain.save(token, account: Keychain.deviceAccount) else {
                throw APIError(status: 0, message: "Couldn't save this device's key to the Keychain")
            }
            defaults.set(device, forKey: "deviceKeyID")
            // Any profile keys from an earlier pairing are no longer needed, so they aren't kept.
            (pairedProfiles + code.bots.map(\.profile)).forEach { Keychain.delete(account: $0) }
        } else if !keepsDeviceKey {
            for entry in code.bots where !Keychain.save(entry.key ?? "", account: entry.profile) {
                throw APIError(status: 0, message: "Couldn't save the key for \(entry.profile) to the Keychain")
            }
            if Keychain.deviceKey != nil {
                Keychain.delete(account: Keychain.deviceAccount)
                defaults.removeObject(forKey: "deviceKeyID")
                // Bots only that key opened have none now. One that's on this server is found again.
                for bot in bots where Keychain.read(account: bot.profile) == nil { remove(bot, remembered: false) }
            }
        }
        if moved {
            // A chat still loading from the old server would save itself again after it's cleared below.
            for request in await ServerTransport.session.allTasks { request.cancel() }
            // Bots of the server left behind go, and so do their keys, which the new one has no business seeing.
            for bot in bots where !code.bots.contains(where: { $0.profile == bot.profile }) { remove(bot, remembered: false) }
            // The server left behind takes this device off its list, as it does on Disconnect.
            if let held, let heldID { Task { _ = try? await held.revokeDevice(heldID) } }
            forgetServer()
            // Bots of the same name keep their look and place, and nothing from the chats they had there.
            MediaStore.shared.clear()
            rowLines.reset()
            chats = [:]
            summaries = [:]
            for index in bots.indices {
                bots[index].sessionId = nil
                bots[index].pickedSession = nil
            }
            forgetChats(keepingPills: true)
        }
        refusedProfiles = []
        removedProfiles.subtract(code.bots.map(\.profile))
        needsPairingAgain = false
        defaults.removeObject(forKey: Self.ownKeyTried)
        serverURL = code.url
        defaults.set(serverURL, forKey: "serverURL")
        // Before the bots are there, since Home opens with the first of them and would ask about notifications.
        if first { Welcome.shared.begin() }
        for entry in code.bots {
            if !bots.contains(where: { $0.profile == entry.profile }) {
                let index = bots.count
                bots.append(Bot(profile: entry.profile, name: Bot.displayName(for: entry.profile),
                                shape: AvatarShape.allCases[index % AvatarShape.allCases.count],
                                color: index == 0 ? .white : BotColor.allCases[(index + 1) % BotColor.allCases.count]))
            }
        }
        persist()
        await refresh(fresh: true)
        // The phone gets its push token at launch, before a first pairing has anywhere to send it.
        await syncDevice()
    }

    nonisolated static func isSameServer(_ saved: String, _ url: URL) -> Bool {
        URL(string: saved).map { ServerAddress.origin($0) == ServerAddress.origin(url) } ?? false
    }

    /// Whether a device key is still good. Only an answer saying it isn't counts, or one from a server with no
    /// bridge to check it: a bridge that's restarting says nothing about the key.
    private nonisolated static func stillWorks(_ api: HermesAPI) async -> Bool {
        do {
            try await api.health()
            return true
        } catch {
            return ![401, 403, 404].contains((error as? APIError)?.status)
        }
    }

    /// The bots that answer, trying again every few seconds until all do or the time runs out.
    nonisolated static func answering(_ bots: [PairingCode.Entry], at url: URL, for seconds: TimeInterval,
                                      check: @Sendable @escaping (PairingCode.Entry) async throws -> Void = { _ in },
                                      pause: Duration = .seconds(3)) async -> ([PairingCode.Entry], Error?) {
        let deadline = Date.now.addingTimeInterval(seconds)
        var ready: [String: PairingCode.Entry] = [:]
        var failure: Error?
        while true {
            let waiting = bots.filter { ready[$0.profile] == nil }
            let results = await withTaskGroup(of: (PairingCode.Entry, Error?).self) { group in
                for entry in waiting {
                    group.addTask {
                        do {
                            try await check(entry)
                            return (entry, nil)
                        } catch {
                            return (entry, error)
                        }
                    }
                }
                var all: [(PairingCode.Entry, Error?)] = []
                for await result in group { all.append(result) }
                return all
            }
            for (entry, error) in results {
                if let error { failure = error } else { ready[entry.profile] = entry }
            }
            if ready.count == bots.count || Date.now >= deadline { break }
            try? await Task.sleep(for: pause)
        }
        return (bots.filter { ready[$0.profile] != nil }, ready.count == bots.count ? nil : failure)
    }

    /// Swaps the short code from setup for this Mac's API keys, then pairs as usual.
    func claim(address: String, code: String, approvedHTTPOrigin: String? = nil) async throws {
        let root = SetupReply.address(address)
        let base = try ServerAddress.validate(root, approvedHTTPOrigin: approvedHTTPOrigin)
        let url = base.appending(path: "app/pair/claim")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Naming itself is how the app asks for a key of its own. An older bridge ignores the name and
        // hands over the profile keys, which still works.
        request.httpBody = try JSONSerialization.data(withJSONObject: ["code": code, "device": ["name": Device.label]])
        ProxyAuth.decorate(&request)
        let (data, status) = try await claimResponse(request)
        guard status == 200 else {
            throw APIError(status: status, message: status == 426 ? "This version of Hermit is too old to pair. Update it, then use the same code."
                           : "That code didn't work. Ask your bot for a new one.")
        }
        // Another service on the same Mac can answer 200 with something that isn't a pairing.
        guard let pairing = try? JSONDecoder().decode(PairingCode.self, from: data) else {
            throw APIError(status: 404, message: "That address isn't Hermit's.")
        }
        // The code went to the address the owner chose. Keys that point anywhere else didn't come from their Mac.
        guard let returned = URL(string: pairing.url), ServerAddress.acceptsReply(returned, from: base) else {
            throw APIError(status: 404, message: "That address isn't Hermit's.")
        }
        try await pair(pairing, settling: true, approvedHTTPOrigin: approvedHTTPOrigin)
    }

    /// After signing in at a proxy in front of the server: if the bridge takes the proxy's word for who you are,
    /// it pairs this device with no code. False when the server still wants a code from setup.
    func claimThroughProxy(address: String) async throws -> Bool {
        let root = SetupReply.address(address)
        guard let url = URL(string: root + "/app/pair/proxy"), url.scheme == "https" else {
            throw APIError(status: 0, message: "That address needs to start with https://.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["device": ["name": Device.label]])
        ProxyAuth.decorate(&request)
        let (data, response) = try await ServerTransport.session.data(for: request)
        try HermesAPI.passProxy(response, for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // An older bridge, or one that pairs only by code, has no such door.
        if status == 404 || status == 405 { return false }
        guard status == 200 else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }?["message"] as? String
            throw APIError(status: status, message: message ?? "Your server didn't let this \(Device.name) pair. Use a code from setup.")
        }
        guard let pairing = try? JSONDecoder().decode(PairingCode.self, from: data),
              let asked = URL(string: root)?.host()?.lowercased(), URL(string: pairing.url)?.host()?.lowercased() == asked else {
            throw APIError(status: 404, message: "That address isn't Hermit's.")
        }
        try await pair(pairing, settling: true)
        return true
    }

    /// Setup ends by restarting things, so a brief outage right after it isn't a failure.
    private func claimResponse(_ request: URLRequest) async throws -> (Data, Int) {
        let deadline = Date.now.addingTimeInterval(30)
        while true {
            do {
                let (data, response) = try await ServerTransport.session.data(for: request)
                // A proxy in front of the Mac wants its own sign-in before the code can reach it.
                try HermesAPI.passProxy(response, for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status < 500 || Date.now >= deadline { return (data, status) }
            } catch let error as URLError {
                if Date.now >= deadline { throw error }
            }
            try await Task.sleep(for: .seconds(3))
        }
    }

    /// After signing in through a reverse proxy, everything that failed against its login page is asked again.
    func refreshAfterSignIn() async {
        guard isPaired else { return }
        await refresh(fresh: true)
    }

    /// Fictional bots with no server behind them. Nothing is saved, and Disconnect leaves it.
    func enterDemo() {
        DemoServer.reset()
        tidingsBeforeDemo = tidingsOn
        isDemo = true
        inbox = DemoData.inbox
        bots = DemoData.bots
        summaries = DemoData.summaries
        // The demo's name is for show. Your own comes back when you leave.
        nameBeforeDemo = userName
        userName = "Alex Rivera"
        // The first thing to try is the thing to see: decisions from several bots, answered in one place.
        pendingScreen = "waiting"
        wrist.forget(self)
    }

    func disconnect() {
        let wasDemo = isDemo
        let restored = isDemo ? nameBeforeDemo : nil
        nameBeforeDemo = nil
        isDemo = false
        Welcome.shared.cancel()
        if let restored { userName = restored }
        running.values.forEach { $0.cancel() }
        // The demo's bots share names with real ones, such as `default`, and never had keys of their own.
        if !wasDemo {
            // Its own key is given back, so the Mac's list doesn't keep a device that has left.
            let api = Keychain.deviceKey != nil ? bridgeAPI : nil, device = defaults.string(forKey: "deviceKeyID")
            Task {
                // A chat still loading would save itself again after everything here is cleared.
                for request in await ServerTransport.session.allTasks { request.cancel() }
                ChatCache.clear()
                if let api, let device { _ = try? await api.revokeDevice(device) }
            }
            pairedProfiles.forEach { Keychain.delete(account: $0) }
            Keychain.delete(account: Keychain.deviceAccount)
            defaults.removeObject(forKey: "deviceKeyID")
        }
        forgetServer()
        MediaStore.shared.clear()
        pluginUpdate = nil
        pluginUpdating = false
        pluginProblem = nil
        pluginLost = nil
        pluginTurn += 1
        pluginFollow?.cancel()
        pluginFollow = nil
        pluginChecked = .distantPast
        if wasDemo, let before = tidingsBeforeDemo { tidingsOn = before }
        tidingsBeforeDemo = nil
        voicePrefs = [:]
        nextMessageOff = []
        botNames = [:]
        bots = []
        summaries = [:]
        rowLines.reset()
        avatarStamps = [:]
        chats = [:]
        pendingDraft = nil
        pendingQuote = nil
        pendingAsk = nil
        serverURL = ""
        defaults.removeObject(forKey: "serverURL")
        persist()
        forgetChats()
    }

    /// What's known about the server itself, which says nothing about the next one.
    private func forgetServer() {
        bridgeMissing = false
        askedPlatform = false
        Host.forget()
        PageCache.clear()
        botsNeedingSetup = []
        removedProfiles = []
        inbox = [:]
        inboxChecked = .distantPast
        forgetWaiting()
        refusedProfiles = []
        groups = []
        overview = nil
        tidings = nil
        botChatIds = [:]
        botChatChecked = [:]
        connectorSites = [:]
        connectorSitesAsked = nil
        defaults.removeObject(forKey: "connectorSites")
        AutoLinks.save([])
        // A change meant for that server isn't one for the next, and neither is a yes to Health or Places.
        unsentSwitches = [:]
        lateSwitches = []
        switchProblems = [:]
        heldSwitches = [:]
        Self.deviceSourcesOn = []
        defaults.removeObject(forKey: Self.deviceSharedKey)
        defaults.removeObject(forKey: WatchRelay.approvesKey)
        Places.shared.pending = []
    }

    /// Everything kept from the chats: on this device, on its widgets and among its notifications. Settings stay.
    /// `keepingPills` leaves which chats show their session pills, a choice about a bot that's staying.
    private func forgetChats(keepingPills: Bool = false) {
        ChatCache.clear()
        PhotoCache.images.removeAll()
        URLCache.shared.removeAllCachedResponses()
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "bot-files"))
        groupPrefs = [:]
        for key in defaults.dictionaryRepresentation().keys where Self.isFromChats(key) && !(keepingPills && key.hasPrefix("sessionPills.")) { defaults.removeObject(forKey: key) }
        UserDefaults(suiteName: AppIdentity.group)?.removeObject(forKey: "lastShared")
        Pins.clear()
        // With no bots left this is an empty inbox, which is what the widgets then show.
        publishSnapshot()
        snapshotPublished = false
        LiveActivities.endAll()
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0)
        badge = nil
        wrist.forget(self)
    }

    /// Saved settings that hold something from a chat, most of them one for each session or bot.
    nonisolated static func isFromChats(_ key: String) -> Bool {
        ["summaries", "groupPrefs", "dismissedHelpers"].contains(key)
            || ["answeredCards.", "dismissedWhy.", "editedCards.", "soloTaken.", "invite.", "inviteSent.", "recap.seen.", "lastRead.", "sessionPills.",
             "archivedSessions.", "appleItems.", "growthSeen."]
                .contains { key.hasPrefix($0) }
    }

    func upsert(_ bot: Bot) {
        if let index = bots.firstIndex(where: { $0.id == bot.id }) {
            // Every refresh hands back each main bot, almost always unchanged. Writing it anyway redrew Home
            // and saved the whole list, since a write through an index always counts as a change.
            guard bots[index] != bot else { return }
            bots[index] = bot
        } else {
            bots.append(bot)
            removedProfiles.remove(bot.profile)
        }
        persist()
    }

    /// Profiles taken off this device, so a refresh doesn't take them for new bots and bring them back.
    /// Pairing again, or adding the bot, clears it.
    @ObservationIgnored private(set) var removedProfiles = Set(UserDefaults.standard.stringArray(forKey: "removedProfiles") ?? []) {
        didSet { if removedProfiles != oldValue { defaults.set(removedProfiles.sorted(), forKey: "removedProfiles") } }
    }

    /// The bots on the Mac to take on: not here yet, and not taken off here.
    nonisolated static func newProfiles(_ known: [String], paired: [String], removed: Set<String>) -> [String] {
        known.filter { !paired.contains($0) && !removed.contains($0) }
    }

    func remove(_ bot: Bot, remembered: Bool = true) {
        bots.removeAll { $0.id == bot.id }
        chats[bot.id] = nil
        summaries[bot.id] = nil
        if !bots.contains(where: { $0.profile == bot.profile }) {
            Keychain.delete(account: bot.profile)
            if remembered, !isDemo { removedProfiles.insert(bot.profile) }
        }
        persist()
    }

    func updateSummary(_ bot: Bot, preview: String, date: Date, read: Bool, fromBot: Bool = false) {
        summaries[bot.id] = BotSummary(preview: preview, date: date, isUnread: !read, fromBot: fromBot)
        if fromBot { rowLines.summarize([(bot.id, preview)]) }
        if read { markRead(bot) }
        publishSnapshot()
    }

    func markRead(_ bot: Bot) { setUnread(false, bot: bot) }

    /// Why the last card didn't move, until one does.
    private(set) var moveProblem: String?

    /// Takes a card off Needs You right away, before the Mac's next report.
    func closeNeed(session: String, card: String) {
        guard var state = inbox[session] else { return }
        state = InboxState(session: state.session, unread: state.unread, working: state.working,
                           needs: state.needs.filter { $0.card != card },
                           upcoming: state.upcoming?.filter { $0.card != card }, private: state.private)
        inbox[session] = state
    }

    /// Whether the Mac knows about a card's day. An older one doesn't, so moving a card isn't offered.
    var canMoveCards: Bool { inbox.values.contains { $0.upcoming != nil } }

    /// Puts a card off until a day, or brings it back now with nil. Shown at once, and put back if the Mac
    /// didn't save it.
    /// The task's answer is whether the Mac saved it, for a page that showed it as moved.
    @discardableResult
    func moveCard(_ card: String, session: String, profile: String, to day: String?) -> Task<Bool, Never>? {
        let before = inbox[session]
        inbox[session] = before?.moving(card: card, to: day)
        publishSnapshot()
        guard let api = api(for: profile) else { return nil }
        return Task {
            do {
                try await api.moveCard(session: session, card: card, day: day)
                moveProblem = nil
                return true
            } catch {
                inbox[session] = before
                publishSnapshot()
                moveProblem = Self.friendly(error)
                return false
            }
        }
    }

    func setUnread(_ unread: Bool, bot: Bot) {
        if !unread { defaults.set(Date.now.timeIntervalSince1970, forKey: "lastRead.\(bot.id)") }
        summaries[bot.id]?.isUnread = unread
        defer { publishSnapshot() }
        guard let session = bot.sessionId else { return }
        // Read first, then write. Doing both in one expression crashed with an exclusivity conflict.
        if var state = inbox[session] {
            state.unread = unread ? max(state.unread, 1) : 0
            inbox[session] = state
        }
        updateBadge()
        guard let api = api(for: bot.profile) else { return }
        Task { try? await api.markInbox(session: session, unread: unread) }
    }

    /// Switches changed here that the Mac hasn't taken yet, by its names for them. Saved, and sent again on each
    /// refresh, so one turned off while the Mac is out of reach doesn't stay on there.
    private(set) var unsentSwitches = UserDefaults.standard.dictionary(forKey: "integrations.unsent") as? [String: Bool] ?? [:] {
        didSet { if unsentSwitches != oldValue { defaults.set(unsentSwitches, forKey: "integrations.unsent") } }
    }
    /// The unsent ones that have been tried, which their rows then say.
    private var lateSwitches = Set((UserDefaults.standard.dictionary(forKey: "integrations.unsent") ?? [:]).keys)
    /// Why the Mac refused a switch, in its own words, until it's changed again.
    private var switchProblems: [String: String] = [:]
    /// The switches as the Mac last had them, to tell a change made here from one just taken from there.
    @ObservationIgnored private var heldSwitches: [String: Bool] = [:]
    /// Counts changes, so an answer the Mac gave before one isn't taken after it.
    @ObservationIgnored private var switchChanges = 0
    @ObservationIgnored private var sendingSwitches = false

    /// Tells the Mac about a switch the owner just changed here, by name.
    func syncIntegrations(changed: [String]) {
        guard !isDemo, isPaired else { return }
        let settings = Integrations.macSettings
        for name in changed {
            guard let value = settings[name], unsentSwitches[name] != nil || heldSwitches[name] != value else { continue }
            unsentSwitches[name] = value
            switchProblems[name] = nil
            switchChanges += 1
        }
        Task { await sendSwitches() }
    }

    /// What to say under a switch: that the Mac refused it, or hasn't got it yet.
    func switchNote(_ name: String) -> String? {
        if let problem = switchProblems[name] { return problem }
        guard lateSwitches.contains(name), let value = unsentSwitches[name] else { return nil }
        return "Your \(Host.name) hasn't got this change yet" + (value ? "" : ", so it's still on there") + ". Hermit keeps trying."
    }

    /// What to send next. Everything turned off goes first and together. Each one turned on goes by itself, so
    /// one the Mac refuses holds nothing else back.
    nonisolated static func nextSwitches(_ unsent: [String: Bool]) -> [String] {
        let off = unsent.filter { !$0.value }.keys.sorted()
        return off.isEmpty ? Array(unsent.keys.sorted().prefix(1)) : off
    }

    /// The Mac's own no, with a reason, as opposed to not getting through to it.
    nonisolated static func isRefusal(_ error: Error) -> Bool {
        guard let error = error as? APIError, (400..<500).contains(error.status) else { return false }
        return ![401, 404, 408, 429].contains(error.status) && !error.message.hasPrefix("Request failed")
    }

    private func sendSwitches() async {
        guard !sendingSwitches, !isDemo, let api = bridgeAPI else { return }
        sendingSwitches = true
        defer { sendingSwitches = false }
        while !unsentSwitches.isEmpty {
            let names = Self.nextSwitches(unsentSwitches)
            let wanted = unsentSwitches.filter { names.contains($0.key) }
            var refusal: String?
            do {
                try await api.saveIntegrations(Integrations.macSettings.merging(wanted) { $1 }, changed: names)
            } catch where Self.isRefusal(error) {
                refusal = error.localizedDescription
            } catch {
                lateSwitches.formUnion(names)
                return
            }
            switchChanges += 1
            for (name, value) in wanted {
                if let refusal { switchProblems[name] = refusal }
                // One turned off is never given up on, whatever the Mac said.
                if refusal != nil, !value { continue }
                heldSwitches[name] = refusal == nil ? value : false
                // Changed again while this was on its way: that one still has to go.
                guard unsentSwitches[name] == value else { continue }
                unsentSwitches[name] = nil
                lateSwitches.remove(name)
                if refusal != nil { Integrations.turnOff(name) }
            }
            if refusal != nil, wanted.values.contains(false) {
                lateSwitches.formUnion(names)
                return
            }
        }
    }

    /// Takes the Mac's switches as they stand, except any changed here that it hasn't got.
    private func refreshSwitches(api: HermesAPI) async {
        await sendSwitches()
        let before = switchChanges
        guard let answer = try? await api.integrations(), before == switchChanges, isPaired else { return }
        let held = answer.filter { unsentSwitches[$0.key] == nil }
        heldSwitches.merge(held) { $1 }
        Integrations.adopt(held)
    }

    func setPinned(_ pinned: Bool, bot: Bot) {
        var updated = bot
        updated.pinned = pinned
        upsert(updated)
    }

    /// Hiding a main bot hides it in Hermes too. A hidden bot still notifies; it just leaves the inbox.
    func setHidden(_ hidden: Bool, bot: Bot) {
        var updated = bot
        updated.hidden = hidden ? true : nil
        upsert(updated)
        guard bot.usesBotChat, let api = api(for: bot.profile) else { return }
        Task { try? await api.setHidden(hidden) }
    }

    func voicePrefs(for profile: String) -> VoicePrefs { voicePrefs[profile] ?? VoicePrefs() }

    /// Shown right away, and put back if the Mac didn't save it.
    func setVoicePrefs(_ prefs: VoicePrefs, profile: String) {
        let previous = voicePrefs(for: profile)
        voicePrefs[profile] = prefs
        guard let api = api(for: profile) else { return }
        Task {
            do {
                try await api.setVoicePrefs(prefs)
            } catch {
                voicePrefs[profile] = previous
                loadError = Self.friendly(error)
            }
        }
    }

    func suggestsNext(_ profile: String) -> Bool { !nextMessageOff.contains(profile) }

    /// Shown right away, and put back if the Mac didn't save it.
    func setSuggestsNext(_ on: Bool, profile: String) {
        if on { nextMessageOff.remove(profile) } else { nextMessageOff.insert(profile) }
        guard let api = api(for: profile) else { return }
        Task {
            do {
                try await api.setSuggestsNext(on)
            } catch {
                // Only this bot's, so another one switched meanwhile stays.
                if on { nextMessageOff.insert(profile) } else { nextMessageOff.remove(profile) }
                loadError = Self.friendly(error)
            }
        }
    }

    func updateGroup(_ room: GroupRoom, change: (inout GroupPrefs) -> Void) {
        change(&groupPrefs[room.id, default: GroupPrefs()])
        defaults.set(try? JSONEncoder().encode(groupPrefs), forKey: "groupPrefs")
    }

    func entries() -> [InboxEntry] {
        let botEntries = sortedBots.map { bot in
            let state = bot.sessionId.flatMap { inbox[$0] }
            let summary = summaries[bot.id]
            return InboxEntry(item: .bot(bot), pinned: bot.pinned == true, hidden: bot.hidden == true,
                              date: summary?.date, unread: state?.unread ?? (summary?.isUnread == true ? 1 : 0),
                              working: state?.working == true, needs: state?.needs ?? [], tool: state?.tool,
                              isPrivate: state?.private == true)
        }
        let groupEntries = groups.map { room in
            let prefs = groupPrefs[room.id] ?? GroupPrefs()
            let date = room.updated.map { Date(timeIntervalSince1970: $0) }
            let unread = prefs.markedUnread || (date?.timeIntervalSince1970 ?? 0) > (prefs.lastRead ?? .infinity)
            return InboxEntry(item: .group(room), pinned: prefs.pinned, hidden: prefs.hidden, date: date,
                              unread: unread ? 1 : 0, working: false, needs: [])
        }
        return InboxEntry.sorted(botEntries + groupEntries)
    }

    /// Asks the Mac for unread counts and live status. A new reply also refreshes the row's preview.
    /// Home and an open chat both poll this, so a call made while one is out waits for that answer instead
    /// of asking again, and one made within a second and a half of the last answer uses it.
    func refreshInbox() async {
        guard Date.now.timeIntervalSince(inboxChecked) > 1.5 else { return }
        await once("inbox") { await self.checkInbox() }
    }

    /// Every chat, which is what the Mac is always asked about: it counts the badge from the chats last asked for.
    var inboxSessions: [[String: String]] {
        bots.compactMap { bot in bot.sessionId.map { ["profile": bot.profile, "session": $0] } }
    }

    /// What was waiting at the last check that got an answer, for Siri when the Mac can't be reached.
    @ObservationIgnored private var keptWaiting: WaitingList?

    /// Saved when it changes, and otherwise once a minute, so its time is right without a write at every poll.
    /// Home and Siri both ask, so an answer to an older request never replaces a newer one's.
    func keepWaiting(_ list: WaitingList) {
        if let kept = keptWaiting ?? WaitingList.load(), kept.checked <= .now {
            if list.checked < kept.checked { return }
            if kept == keptWaiting, kept.items == list.items, kept.covered == list.covered,
               list.checked.timeIntervalSince(kept.checked) < 60 { return }
        }
        keptWaiting = list
        list.save()
    }

    private func forgetWaiting() {
        keptWaiting = nil
        WaitingList.forget()
    }

    /// Bots whose key the Mac last refused. While any is here, Siri reads nothing saved: this device may have been
    /// removed. Kept between launches, until that bot answers again or the device is paired again.
    @ObservationIgnored private var refusedProfiles = Set(UserDefaults.standard.stringArray(forKey: "refusedProfiles") ?? []) {
        didSet { if refusedProfiles != oldValue { defaults.set(refusedProfiles.sorted(), forKey: "refusedProfiles") } }
    }
    var readsSaved: Bool { refusedProfiles.isDisjoint(with: pairedProfiles) }

    func noteRefused(_ profile: String) {
        refusedProfiles.insert(profile)
        forgetWaiting()
        wrist.forget(self)
    }

    func noteAnswered(_ profile: String) { if refusedProfiles.contains(profile) { refusedProfiles.remove(profile) } }

    @ObservationIgnored private var inboxChecked = Date.distantPast
    @ObservationIgnored private var snapshotPublished = false

    private func checkInbox() async {
        guard !isDemo, let profile = pairedProfiles.first, let api = api(for: profile) else {
            // The demo's rows still reach the widgets, once, and the watch, which can answer one.
            if !snapshotPublished { publishSnapshot(); snapshotPublished = true }
            if isDemo, wrist.hasWatch, let states = try? await bridgeAPI?.inbox(inboxSessions), isDemo {
                wrist.note(states, checked: .now, store: self)
            }
            return
        }
        let server = serverURL, asked = Date.now
        let items: [InboxState]
        do {
            items = try await api.inbox(inboxSessions)
            // Disconnected, or paired elsewhere, while the answer was on its way.
            guard server == serverURL else { return }
        } catch {
            if server == serverURL, SiriAnswers.isRefusal(error) { noteRefused(profile) }
            return
        }
        inboxChecked = .now
        noteAnswered(profile)
        if deviceOwed { Task { await syncDevice() } }
        keepWaiting(WaitingList(states: items, bots: sortedBots, checked: asked))
        wrist.note(items, checked: asked, store: self)
        let latest = Dictionary(items.map { ($0.session, $0) }) { first, _ in first }
        // Most polls bring nothing new. Then nothing is written, so Home isn't redrawn every few seconds and
        // the widgets' copy in the app group isn't read back and compared.
        guard latest != inbox || !snapshotPublished else {
            updateBadge()
            return
        }
        let stale = Set(items.filter { Self.rowIsStale(was: inbox[$0.session], now: $0) }.map(\.session))
        inbox = latest
        rowLines.updateActivity(items)
        updateBadge()
        publishSnapshot()
        snapshotPublished = true
        // Only the rows with news. Every bot's row, and the bot list, used to be reloaded for one reply.
        if !stale.isEmpty { await refresh(sessions: stale) }
    }

    /// Runs `work` unless the same kind is already running, in which case it waits for that one to finish.
    /// Polls, coming back to the app and pull to refresh all ask for the same things, often at once.
    @ObservationIgnored private var running: [String: Task<Void, Never>] = [:]

    private func once(_ kind: String, _ work: @escaping @MainActor () async -> Void) async {
        if let current = running[kind] {
            await current.value
            return
        }
        let task = Task { await work() }
        running[kind] = task
        await task.value
        running[kind] = nil
    }

    /// True when a row's preview and time can no longer be right: something arrived or was read, a bot
    /// just finished working, or what it's waiting on changed. Unread counts alone miss a reply you've
    /// already seen elsewhere and anything you sent from another device.
    nonisolated static func rowIsStale(was: InboxState?, now: InboxState) -> Bool {
        guard let was else { return now.unread > 0 }
        return was.unread != now.unread || (was.working && !now.working) || was.needs != now.needs
    }

    /// Set when the count changes, and otherwise at most every half minute. Every inbox poll used to set it,
    /// every two or three seconds. It's still set again now and then because a push also sets the badge,
    /// with the Mac's count, so what this remembers can stop being what the icon shows.
    @ObservationIgnored private var badge: (count: Int, at: Date)?

    private func updateBadge() {
        let count = inbox.values.reduce(0) { $0 + $1.unread }
        if let badge, badge.count == count, Date.now.timeIntervalSince(badge.at) < 30 { return }
        badge = (count, .now)
        UNUserNotificationCenter.current().setBadgeCount(count)
    }

    /// Takes names and faces from Hermes, so a change on the Mac appears here too.
    /// Picks up bots created on the Mac after pairing, so they appear without pairing again. The default
    /// bot's key is what the Mac asks for, and a phone paired through setup has it.
    private func adoptNewBots(_ known: [String]) async {
        guard let main = api(for: "default") else { return }
        let removed = removedProfiles
        let missing = Self.newProfiles(known, paired: pairedProfiles, removed: removed)
        guard let found = try? await main.newBots(have: pairedProfiles + removed.sorted()) else { return }
        botsNeedingSetup = (found.unready ?? []).filter { known.contains($0) && !removed.contains($0) }
        guard !missing.isEmpty else { return }
        for entry in found.bots where missing.contains(entry.profile)
            && (hasDeviceKey || entry.key.map { Keychain.save($0, account: entry.profile) } == true) {
            let index = bots.count
            bots.append(Bot(profile: entry.profile, name: Bot.displayName(for: entry.profile),
                            shape: AvatarShape.allCases[index % AvatarShape.allCases.count],
                            color: BotColor.allCases[(index + 1) % BotColor.allCases.count]))
        }
        persist()
    }

    /// Makes a full bot on the Mac, then takes it on here with the look chosen for it.
    func createBot(name: String, job: String, shape: AvatarShape, color: BotColor) async throws {
        guard let main = api(for: "default") else {
            throw APIError(status: 0, message: "Connect \(Bot.displayName(for: "default")) first. New bots are made through it.")
        }
        let profile = try await main.createBot(name: name, job: job)
        // A bot of that name taken off this device earlier would otherwise keep the new one off it too.
        removedProfiles.remove(profile)
        await syncFromHermes()
        guard var bot = bots.first(where: { $0.profile == profile && $0.usesBotChat }) else {
            throw APIError(status: 0, message: "\(name) was made, but hasn't appeared here yet. Close this and pull to refresh.")
        }
        bot.shape = shape
        bot.color = color
        upsert(bot)
        chat(for: bot).applyBot(bot)
    }

    func syncFromHermes() async {
        guard let profile = pairedProfiles.first, let api = api(for: profile) else { return }
        // The demo only takes names and switches back, after a change made on a bot's profile. Its groups,
        // link rules and new bots would replace the owner's own saved ones.
        if !isDemo {
            if groupPrefs.isEmpty { loadGroupPrefs() }
            Task { await refreshGroups(api: api) }
            Task {
                if let rules = try? await api.linkRules() { AutoLinks.save(rules) }
                // Messages and Notes are the Mac's switches, the same on every device, so this copy takes the
                // Mac's word for them. It used to send its own each time, and whichever copy still had Notes
                // off switched it off for all the others.
                await refreshSwitches(api: api)
            }
        }
        guard let infos = try? await api.bots() else { return }
        // A bot taken on from a folder that was never a profile can't answer, and its row failed every refresh.
        for bot in bots where !Bot.isProfileName(bot.profile) { remove(bot, remembered: false) }
        if !isDemo { await adoptNewBots(infos.map(\.profile).filter(Bot.isProfileName)) }
        // A face is loaded once per stamp. Loading it again read it from disk and copied it into the app
        // group, resized, on the main thread, for every bot on every refresh.
        let faces = infos.compactMap { info in info.avatar.map { (info.profile, $0) } }.filter { avatarStamps[$0.0] != $0.1 }
        await withTaskGroup(of: Void.self) { group in
            for (profile, stamp) in faces {
                group.addTask { await AvatarStore.shared.load(profile: profile, stamp: stamp, api: api) }
            }
        }
        for (profile, stamp) in faces where AvatarStore.shared.image(for: profile) != nil { avatarStamps[profile] = stamp }
        for info in infos {
            // Assigned only when different: writing into a dictionary entry always counts as a change.
            let name = info.title ?? Bot.displayName(for: info.profile)
            if botNames[info.profile] != name { botNames[info.profile] = name }
            let prefs = VoicePrefs(calls: info.voiceCalls ?? true, shareContext: info.voiceContext ?? true)
            if voicePrefs[info.profile] != prefs { voicePrefs[info.profile] = prefs }
            if info.nextMessage == false {
                if !nextMessageOff.contains(info.profile) { nextMessageOff.insert(info.profile) }
            } else if nextMessageOff.contains(info.profile) {
                nextMessageOff.remove(info.profile)
            }
            for var bot in bots where bot.profile == info.profile && bot.usesBotChat {
                // Hermes owns a main bot's identity. Older builds could override it in the app.
                bot.customLook = nil
                bot.name = info.title ?? Bot.displayName(for: info.profile)
                if bot.pinned == nil, info.pinned == true { bot.pinned = true }
                bot.hidden = info.hidden == true ? true : nil
                upsert(bot)
                chat(for: bot).applyBot(bot)
            }
        }
    }

    /// The face stamp loaded this session, by profile.
    @ObservationIgnored private var avatarStamps: [String: Int] = [:]

    private func refreshGroups(api: HermesAPI) async {
        guard let rooms = try? await api.groups() else { return }
        groups = rooms
        // A room seen for the first time starts read.
        for room in rooms where groupPrefs[room.id]?.lastRead == nil {
            updateGroup(room) { $0.lastRead = Date.now.timeIntervalSince1970 }
        }
    }

    func registerDevice(token: String) async {
        defaults.set(token, forKey: "deviceToken")
        await syncDevice()
    }

    /// The token PushKit gave this install for calls, or nil when it's taken away.
    func registerCalls(token: String?) async {
        if let token { defaults.set(token, forKey: "voipToken") } else { defaults.removeObject(forKey: "voipToken") }
        await syncDevice()
    }

    var callToken: String? { defaults.string(forKey: "voipToken") }

    /// Whether a bot may ring this device when it decides something needs a call. Off until you turn it on.
    var botsCanCall: Bool {
        get { _ = callSettings; return defaults.bool(forKey: "botsCanCall") }
        set {
            defaults.set(newValue, forKey: "botsCanCall")
            callSettings += 1
            Task { await syncDevice() }
        }
    }

    /// Routines that ring you when they finish, keyed as `profile/Routine name`.
    func isRoutineRinging(_ profile: String, _ routine: String) -> Bool {
        _ = callSettings
        return (defaults.stringArray(forKey: "ringingRoutines") ?? []).contains("\(profile)/\(routine)")
    }

    /// Notifications were turned off for this routine by hand. It doesn't ring either, whatever its call switch says.
    func isRoutineMuted(_ profile: String, _ routine: String) -> Bool {
        (defaults.stringArray(forKey: "mutedRoutines") ?? []).contains("\(profile)/\(routine)")
    }

    /// How many of these routines still ring this device when they finish. "Bots can call you" doesn't stop them.
    func routinesThatRing(_ jobs: [String: [Job]]) -> Int {
        jobs.reduce(0) { count, entry in
            guard !isMuted(entry.key) else { return count }
            return count + Set(entry.value.compactMap(\.name)).filter { isRoutineRinging(entry.key, $0) && !isRoutineMuted(entry.key, $0) }.count
        }
    }

    func setRoutineRinging(_ rings: Bool, profile: String, routine: String) {
        var list = Set(defaults.stringArray(forKey: "ringingRoutines") ?? [])
        if rings { list.insert("\(profile)/\(routine)") } else { list.remove("\(profile)/\(routine)") }
        defaults.set(Array(list).sorted(), forKey: "ringingRoutines")
        callSettings += 1
        Task { await syncDevice() }
    }

    /// Bumped when a call setting changes, so views reading them redraw. The settings live in UserDefaults.
    private var callSettings = 0

    private func loadGroupPrefs() {
        guard let data = defaults.data(forKey: "groupPrefs") else { return }
        groupPrefs = (try? JSONDecoder().decode([String: GroupPrefs].self, from: data)) ?? [:]
    }

    /// Whether a routine's results notify you. One that keeps running is quiet until you turn it on; the morning
    /// brief, and a check with an end, notify until you turn them off. Keyed as `profile/Routine name`. The bridge
    /// decides the same way (`arrives_quietly`).
    func routineNotifies(_ profile: String, _ routine: String, keepsRunning: Bool) -> Bool {
        let key = "\(profile)/\(routine)"
        if (defaults.stringArray(forKey: "mutedRoutines") ?? []).contains(key) { return false }
        return !keepsRunning || routine == MorningBriefView.name || (defaults.stringArray(forKey: "loudRoutines") ?? []).contains(key)
    }

    func setRoutineNotifies(_ on: Bool, profile: String, routine: String) {
        let key = "\(profile)/\(routine)"
        var muted = Set(defaults.stringArray(forKey: "mutedRoutines") ?? [])
        var loud = Set(defaults.stringArray(forKey: "loudRoutines") ?? [])
        if on { muted.remove(key); loud.insert(key) } else { muted.insert(key); loud.remove(key) }
        defaults.set(muted.sorted(), forKey: "mutedRoutines")
        defaults.set(loud.sorted(), forKey: "loudRoutines")
        Task { await syncDevice() }
    }

    func isMuted(_ profile: String) -> Bool {
        (defaults.stringArray(forKey: "mutedProfiles") ?? []).contains(profile) || muteEnd(profile) != nil
    }

    /// When a timed mute ends, or nil if the bot isn't on a timed mute.
    func muteEnd(_ profile: String) -> Date? {
        guard let end = mutedUntil[profile], end > Date.now.timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: end)
    }

    /// Mutes for good, or unmutes. A timed mute is replaced either way.
    func setMuted(_ muted: Bool, profile: String) {
        var list = Set(defaults.stringArray(forKey: "mutedProfiles") ?? [])
        if muted { list.insert(profile) } else { list.remove(profile) }
        defaults.set(Array(list), forKey: "mutedProfiles")
        var until = mutedUntil
        until[profile] = nil
        mutedUntil = until
        Task { await syncDevice() }
    }

    /// Mutes until a time. The Mac lifts it on time, even if the app never opens.
    func mute(_ profile: String, until end: Date) {
        var list = Set(defaults.stringArray(forKey: "mutedProfiles") ?? [])
        list.remove(profile)
        defaults.set(Array(list), forKey: "mutedProfiles")
        var until = mutedUntil
        until[profile] = end.timeIntervalSince1970
        mutedUntil = until
        Task { await syncDevice() }
    }

    /// Timed mutes still running, keyed by profile, as seconds since 1970.
    private var mutedUntil: [String: Double] {
        get {
            let now = Date.now.timeIntervalSince1970
            return ((defaults.dictionary(forKey: "mutedUntil") as? [String: Double]) ?? [:]).filter { $0.value > now }
        }
        set { defaults.set(newValue, forKey: "mutedUntil") }
    }

    /// Something the Mac should know about this device hasn't reached it yet.
    @ObservationIgnored private var deviceOwed = false
    @ObservationIgnored private var sendingDevice = false

    /// One at a time, and again after one that was out when something changed, so an older request never lands last
    /// and undoes a newer choice, such as the lock. One that fails is owed until the inbox next gets an answer.
    private func syncDevice() async {
        deviceOwed = true
        guard !sendingDevice else { return }
        sendingDevice = true
        defer { sendingDevice = false }
        while deviceOwed {
            deviceOwed = false
            do { try await sendDevice() } catch { deviceOwed = true; return }
        }
    }

    private func sendDevice() async throws {
        // The demo has no Mac to send this device's push token to.
        guard !isDemo else { return }
        guard let token = defaults.string(forKey: "deviceToken"), let profile = pairedProfiles.first,
              let api = api(for: profile) else { return }
        let sandbox = PushEnvironment.isSandbox
        try await api.registerDevice(token: token, sandbox: sandbox,
                                      muted: defaults.stringArray(forKey: "mutedProfiles") ?? [],
                                      mutedRoutines: defaults.stringArray(forKey: "mutedRoutines") ?? [],
                                      mutedUntil: mutedUntil, callToken: callToken, botsCanCall: botsCanCall,
                                      ringingRoutines: defaults.stringArray(forKey: "ringingRoutines") ?? [],
                                      loudRoutines: defaults.stringArray(forKey: "loudRoutines") ?? [],
                                      liveToken: LiveActivities.startToken, locked: AppLock.isOn)
    }

    /// The token that lets the Mac start a Live Activity here, or its removal when they're switched off, and
    /// whether that start may name the bot.
    func liveStartChanged() async { await syncDevice() }

    /// Reloads every row. A call made while one is running waits for it rather than starting a second, unless
    /// `fresh`, which is for after the bot list itself changed, when the running one may have missed it.
    func refresh(fresh: Bool = false) async {
        if fresh, let current = running["refresh"] { await current.value }
        await once("refresh") { await self.reloadRows() }
    }

    /// Reloads only the rows of these chats, for news the inbox poll noticed.
    func refresh(sessions: Set<String>) async {
        await once("refresh-rows") { await self.reloadRows(only: sessions) }
    }

    /// Each profile's Bot Chat session, once looked up, so a chat moved off it can tell it apart.
    @ObservationIgnored var botChatIds: [String: String] = [:]

    /// When each main bot's Bot Chat was last looked up, by profile. It rarely changes, so a refresh asks
    /// at most every five minutes. Before, every row asked on every refresh, two requests per bot.
    @ObservationIgnored private var botChatChecked: [String: Date] = [:]

    private func reloadRows(only sessions: Set<String>? = nil) async {
        if sessions == nil { Task { await loadConnectorSites() } }
        guard !isDemo else { return }
        // Kept until the end, so a standing error doesn't vanish and come back while each refresh runs.
        var failure: String?
        defer {
            if needsPairingAgain, !hasDeviceKey { failure = Self.pairAgain }
            if sessions == nil, loadError != failure { loadError = failure }
        }
        if sessions == nil {
            // Asked alongside the rest rather than first, so it doesn't add a round trip to every refresh.
            let main = pairedProfiles.first.flatMap { api(for: $0) }
            async let missing = main?.bridgeIsMissing()
            await syncFromHermes()
            if let missing = await missing { bridgeMissing = missing }
            // What Hermes runs on, asked once a launch. The app's wording and its Mac-only switches follow it.
            if !askedPlatform, let status = try? await main?.bridgeStatus() {
                askedPlatform = true
                Host.noted(status.platform)
            }
        }
        var summariesChanged = false
        let chosen = sessions.map { wanted in bots.filter { $0.sessionId.map(wanted.contains) == true } } ?? bots
        await withTaskGroup(of: (Bot, String?, BotSummary?, String?).self) { group in
            for bot in chosen {
                guard let api = api(for: bot.profile) else { continue }
                let lookUp = bot.followsBotChat && (bot.sessionId == nil
                    || Date.now.timeIntervalSince(botChatChecked[bot.profile] ?? .distantPast) > 300)
                if lookUp { botChatChecked[bot.profile] = .now }
                group.addTask {
                    do {
                        let session: String?
                        if lookUp {
                            session = try await api.botChat().id
                        } else {
                            session = bot.sessionId
                        }
                        guard let session else { return (bot, nil, nil, nil) }
                        let rows = try await api.recentMessages(session: session)
                        let last = ChatModel.buildLines(rows).last { line in
                            switch line.kind {
                            case .user, .assistant, .handoff: true
                            default: false
                            }
                        }
                        var preview = ""
                        var isHandoff = false
                        var fromBot = false
                        switch last?.kind {
                        case .user(let text): preview = text
                        case .assistant(let text): preview = MessageMedia.preview(text); fromBot = true
                        case .handoff(let handoff):
                            preview = "Messaged \(Bot.displayName(for: AppStore.profile(handle: handoff.handle))): \(handoff.text)"
                            isHandoff = true
                        default: break
                        }
                        let stamp = rows.last(where: { $0.role == "assistant" && !$0.content.isEmpty })?.timestamp
                        return (bot, session, BotSummary(preview: preview, date: stamp.map { Date(timeIntervalSince1970: $0) },
                                                         isHandoff: isHandoff, fromBot: fromBot), nil)
                    } catch {
                        return (bot, nil, nil, Self.friendly(error))
                    }
                }
            }
            for await (bot, session, summary, error) in group {
                if let error {
                    failure = error
                    // The chat may be gone, so the next refresh looks for it again.
                    botChatChecked[bot.profile] = nil
                }
                if session != nil { noteAnswered(bot.profile) }
                if let session, bot.followsBotChat, botChatIds[bot.profile] != session { botChatIds[bot.profile] = session }
                if let session, session != bot.sessionId, var current = bots.first(where: { $0.id == bot.id }) {
                    current.sessionId = session
                    upsert(current)
                }
                // A bot removed, or a device disconnected, while this was out leaves no preview behind.
                guard var summary, bots.contains(where: { $0.id == bot.id }) else { continue }
                let lastRead = defaults.double(forKey: "lastRead.\(bot.id)")
                summary.isUnread = lastRead > 0 && (summary.date?.timeIntervalSince1970 ?? 0) > lastRead
                // Writing into a dictionary entry always counts as a change, so only a different one is written.
                guard summaries[bot.id] != summary else { continue }
                summaries[bot.id] = summary
                summariesChanged = true
            }
        }
        if summariesChanged { defaults.set(try? JSONEncoder().encode(summaries), forKey: "summaries") }
        // Previews and names reach the widgets here, now that an unchanged inbox poll no longer publishes.
        publishSnapshot()
        rowLines.summarize(bots.compactMap { bot in
            summaries[bot.id].flatMap { $0.fromBot == true ? (bot.id, $0.preview) : nil }
        })
        await preloadTopChats()
    }

    /// The chats most likely to be opened next, read from disk one at a time.
    private func preloadTopChats() async {
        let top = entries().lazy.compactMap { entry -> Bot? in
            if case .bot(let bot) = entry.item { return bot }
            return nil
        }.prefix(8)
        for bot in top { await chat(for: bot).preload() }
    }

    /// Turns transport errors into something a person can act on.
    nonisolated static func friendly(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .timedOut, .networkConnectionLost, .dnsLookupFailed:
                return "Can't reach Hermes. Check that your \(Host.name) is on and, if you use Tailscale, that it's connected."
            default: break
            }
        }
        if error is DecodingError {
            return "Hermes sent something Hermit didn't understand. Updating the Hermit plugin on your \(Host.name) may fix it."
        }
        // Only the bare status needs words. Messages written for people pass through as they are.
        // The Mac's own bare "not found" is no more use to a person than a status.
        if let api = error as? APIError, api.message.hasPrefix("Request failed") || api.message == "not found" {
            switch api.status {
            case 401, 403: return "This bot's key no longer works. Pair it again in Settings."
            case 404: return "Hermes doesn't have that. Updating the Hermit plugin on your \(Host.name) may fix it."
            case 500...: return "Hermes is restarting or not responding. Try again in a minute."
            default: return "Hermes couldn't do that. Try again."
            }
        }
        return error.localizedDescription
    }

    private func persist() {
        // Nothing about the demo is saved: its bots would come back as if they'd been paired.
        guard !isDemo else { return }
        defaults.set(try? JSONEncoder().encode(bots), forKey: "bots")
        mirrorForShareExtension()
    }

    func addGroup(_ room: GroupRoom) { groups.insert(room, at: 0) }
    func removeGroup(_ room: GroupRoom) { groups.removeAll { $0.id == room.id } }

    #if DEBUG
    /// Simulator-only seeding through `SIMCTL_CHILD_*`, so keys never enter the repo.
    private func applyLaunchOverrides() {
        let env = ProcessInfo.processInfo.environment
        if env["HERMES_DEMO"] != nil {
            enterDemo()
        } else if let url = env["HERMES_URL"], let key = env["HERMES_KEY"] {
            let profile = env["HERMES_PROFILE"] ?? "default"
            serverURL = url
            Keychain.save(key, account: profile)
            if bots.isEmpty {
                bots = [Bot(profile: profile, name: Bot.displayName(for: profile), shape: .drop, color: .white)]
            }
        }
        // HERMES_PAIR_ADDRESS and HERMES_PAIR_CODE pair as the first screen does with a short code, so a debug
        // Mac app can be paired for a walk-through without typing into it.
        if !isPaired, let address = env["HERMES_PAIR_ADDRESS"], let code = env["HERMES_PAIR_CODE"] {
            Task { try? await claim(address: address, code: code) }
        }
        // HERMES_SHORTCUT_CALL=<profile> does what the Call Bot shortcut does, to try it without Siri.
        if let who = env["HERMES_SHORTCUT_CALL"] {
            pendingCall = who
            pendingProfile = who
        }
    }
    #endif
}
