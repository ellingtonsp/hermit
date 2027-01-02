import SwiftUI

// Settings cards that gather a few switches by what they're about: bots, cards, features and voice. Each keeps
// its own switches and tells the Mac when one it enforces changes.

/// Who your bots are and what they can reach.
struct BotsSettingsCard: View {
    /// The main bot's, which new bots start from. Nil while it isn't known.
    let model: String?
    let onModel: () -> Void
    let onPair: () -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        SettingsCard {
            NavigationLink {
                ModelPickerView(scope: .global, current: model) { onModel() }
            } label: {
                SettingsRow(title: "Default model", value: model)
            }
            CardDivider()
            Button(action: onPair) {
                SettingsRow(title: "Pair more bots", subtitle: store.pairedProfiles.count == 1 ? "1 bot paired" : "\(store.pairedProfiles.count) bots paired")
            }
            CardDivider()
            NavigationLink { ConnectorsView() } label: {
                SettingsRow(title: "Connectors", subtitle: "Sign in to Notion, Linear and your own")
            }
            CardDivider()
            NavigationLink { ConnectAppsView() } label: {
                SettingsRow(title: "Tools and skills", subtitle: "What your bots can use and have learned")
            }
        }
    }
}

/// How cards look, and what their buttons may do.
struct CardsSettingsCard: View {
    @AppStorage(Decisions.confirmDismissalKey) private var confirmDismissal = true
    @AppStorage(Integrations.cardHelpers) private var cardHelpers = true
    @AppStorage(Integrations.cardActions) private var cardActions = false
    @AppStorage(Integrations.infoCards) private var infoCards = true
    @AppStorage(CardLook.key) private var look = true
    @Environment(AppStore.self) private var store

    var body: some View {
        SettingsCard {
            ToggleRow(title: "Confirm before dismissing", subtitle: "Ask before marking a decision card as not needed, on this \(Device.name)",
                      isOn: $confirmDismissal)
            CardDivider()
            NavigationLink { CardDesignsView() } label: {
                SettingsRow(title: "Card designs", subtitle: "Layouts your bots made for their cards")
            }
            CardDivider()
            ToggleRow(title: "Card covers and colors", subtitle: "Covers, icons and colors your bots pick. Turn off for plain cards on this \(Device.name).",
                      isOn: $look)
            CardDivider()
            NavigationLink { BarAndAppsSettingsView() } label: {
                SettingsRow(title: "Status bars and mini apps", subtitle: "What each bot pins and runs for you")
            }
            CardDivider()
            ToggleRow(title: "Information cards", subtitle: "Bots show numbers, lists, finished work and what routines found as cards you can act on, not only drafts and questions",
                      isOn: $infoCards, held: "infoCards")
            CardDivider()
            ToggleRow(title: "Card helpers", subtitle: "Work you ask a busy bot for from a card goes to a helper. Your answers still go to the bot.",
                      isOn: $cardHelpers, held: "cardHelpers")
            CardDivider()
            ToggleRow(title: "Card actions", subtitle: "Card buttons can use a bot's connectors, such as marking a Notion page done. You confirm each one.",
                      isOn: $cardActions, held: "cardActions")
        }
        .onChange(of: cardHelpers) { store.syncIntegrations(changed: ["cardHelpers"]) }
        .onChange(of: cardActions) { store.syncIntegrations(changed: ["cardActions"]) }
        .onChange(of: infoCards) { store.syncIntegrations(changed: ["infoCards"]) }
    }
}

/// What bots do for you beyond the chat.
struct FeaturesSettingsCard: View {
    @AppStorage(Integrations.nextMessage) private var nextMessage = true
    @AppStorage(Recap.afterKey) private var recapAfter = 0
    @AppStorage(MessageMedia.key) private var images = true
    @Environment(AppStore.self) private var store

    var body: some View {
        SettingsCard {
            ToggleRow(title: "Images in chat", subtitle: "Pictures a bot sends show in its message, on this \(Device.name)", isOn: $images)
                .onChange(of: images) { AutoLinks.refresh() }
            CardDivider()
            ToggleRow(title: "Suggested messages", subtitle: "After a reply, the empty box may offer what to send next. Press space to use it. Uses a model each time.",
                      isOn: $nextMessage, held: "nextMessage")
            if nextMessage { NextMessageModelRow() }
            CardDivider()
            ProjectsSettingsRows()
            CardDivider()
            NavigationLink { TidingsSettingsView() } label: {
                SettingsRow(title: "Tidings", subtitle: "Cards about what needs you, from the chats and sources you allow",
                            value: store.tidingsOn ? "On" : "Off")
            }
            CardDivider()
            NavigationLink { MorningBriefView() } label: {
                SettingsRow(title: "Morning brief", subtitle: "Your day, written each morning, with a call if you want one")
            }
            CardDivider()
            NavigationLink { RoutinesView() } label: {
                SettingsRow(title: "Routines", subtitle: "Things your bots do on a schedule")
            }
            CardDivider()
            NavigationLink { RecapSettingsView() } label: {
                SettingsRow(title: "Summaries", subtitle: "Of your inbox, and of a chat you come back to",
                            value: store.overview?.on == true || recapAfter > 0 ? "On" : "Off")
            }
            CardDivider()
            NavigationLink { WatchingView() } label: {
                SettingsRow(title: "Watching", subtitle: "What Hermit may look at by itself, such as mail and calendars, to warn you first")
            }
        }
        .onChange(of: nextMessage) { store.syncIntegrations(changed: ["nextMessage"]) }
    }
}

/// The Projects switch and what it brings, inside a card. Each switch tells the computer itself, so these work
/// wherever they're shown.
struct ProjectsSettingsRows: View {
    @AppStorage(Integrations.subjects) private var projects = false
    @AppStorage(Integrations.prepareWork) private var prepareWork = true
    @AppStorage(Integrations.pageRefresh) private var pageRefresh = true
    @AppStorage(Integrations.nextStep) private var nextStep = true
    @Environment(AppStore.self) private var store

    var body: some View {
        ToggleRow(title: "Projects", subtitle: "Preview: cards about the same thing, such as a trip or a deal, gather on a page of their own, under Projects",
                  isOn: $projects, held: "subjects")
            .onChange(of: projects) { store.syncIntegrations(changed: ["subjects"]) }
        if projects {
            CardDivider()
            ToggleRow(title: "Next steps", subtitle: "Each project's page suggests what to do next, even if that's to archive it. Nothing happens until you tap.",
                      isOn: $nextStep, held: "nextStep")
                .onChange(of: nextStep) { store.syncIntegrations(changed: ["nextStep"]) }
            CardDivider()
            ToggleRow(title: "Prepared work", subtitle: "Replies, calendar time and record changes, ready to approve. Reads the mail and calendar that are on in Watching. Nothing is sent until you tap.",
                      isOn: $prepareWork, held: "prepareWork")
                .onChange(of: prepareWork) { store.syncIntegrations(changed: ["prepareWork"]) }
            CardDivider()
            ToggleRow(title: "Refresh project pages", subtitle: "Each morning, and during the day after something new comes in. Covers projects in Focus and Active.",
                      isOn: $pageRefresh, held: "pageRefresh")
                .onChange(of: pageRefresh) { store.syncIntegrations(changed: ["pageRefresh"]) }
            CardDivider()
            NavigationLink { FinderSettingsView() } label: {
                SettingsRow(title: "Find projects", subtitle: "Files cards and suggests projects, from the bots you choose", value: nil)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Calls and dictation: which service carries them, and what the Mac may do for them.
struct VoiceSettingsCard: View {
    @AppStorage("voiceBilling") private var voiceBilling = VoiceCatalog.defaultBilling
    @AppStorage(DictationEngine.key) private var dictationEngine = DictationEngine.apple.rawValue
    @AppStorage(Integrations.macCalls) private var macCalls = true
    @AppStorage(Integrations.macDictation) private var macDictation = true
    @AppStorage(Integrations.dictationTidy) private var dictationTidy = true
    @Environment(AppStore.self) private var store

    var body: some View {
        SettingsCard {
            NavigationLink { VoiceSettingsView() } label: {
                SettingsRow(title: "Voice service", subtitle: (CallService(rawValue: voiceBilling) ?? .api).title)
            }
            CardDivider()
            NavigationLink { DictationSettingsView() } label: {
                let engine = DictationEngine(rawValue: dictationEngine) ?? .apple
                SettingsRow(title: "Dictation", subtitle: engine.detail, value: engine.shortTitle)
            }
            CardDivider()
            ToggleRow(title: "Calls on the \(Host.name)", subtitle: "Lets you pick Hermes on your \(Host.name) as the voice service. Off, no device can.",
                      isOn: $macCalls, held: "macCalls")
            CardDivider()
            ToggleRow(title: "Dictation on the \(Host.name)", subtitle: "Lets you pick your \(Host.name) under Dictation. Off, no device can.",
                      isOn: $macDictation, held: "macDictation")
            CardDivider()
            ToggleRow(title: "Tidy dictation", subtitle: "A model Hermes is set up with, which may be online, fixes punctuation and spoken corrections",
                      isOn: $dictationTidy, held: "dictationTidy")
        }
        .onChange(of: macCalls) { store.syncIntegrations(changed: ["macCalls"]) }
        .onChange(of: macDictation) { store.syncIntegrations(changed: ["macDictation"]) }
        .onChange(of: dictationTidy) { store.syncIntegrations(changed: ["dictationTidy"]) }
    }
}

/// Shown once Hermit is on a paired watch. The iPhone checks the switch again at every answer.
struct WatchApprovalsRow: View {
    @Environment(AppStore.self) private var store
    @AppStorage(WatchRelay.approvesKey) private var approves = false
    @AppStorage("appLock") private var locked = false

    var body: some View {
        if store.wrist.hasWatch {
            CardDivider()
            ToggleRow(title: "Approve from Apple Watch",
                      subtitle: locked ? "Not while Hermit asks for \(SettingsView.unlockName). The watch shows only a lock."
                          : "Allow or Deny what a bot asks, such as running a command on your \(Host.name). The watch has to be unlocked and on your wrist.",
                      isOn: $approves)
                .onChange(of: approves) { store.wrist.share(store) }
        }
    }
}

/// Beside the approval switch, and its own: answering a bot in words allows nothing on the computer.
struct WatchChatRow: View {
    @Environment(AppStore.self) private var store
    @AppStorage(WatchRelay.chatsKey) private var chats = true
    @AppStorage("appLock") private var locked = false

    var body: some View {
        if store.wrist.hasWatch {
            CardDivider()
            ToggleRow(title: "Chat from Apple Watch",
                      subtitle: locked ? "Not while Hermit asks for \(SettingsView.unlockName). The watch shows only a lock."
                          : "Read your bots' latest messages and write back. Chats about private projects stay on this iPhone.",
                      isOn: $chats)
                .onChange(of: chats) { store.wrist.share(store) }
        }
    }
}

/// Live Activities, beside the other ways Hermit gets your attention. Not on the Mac, which has none.
struct LiveActivitiesRow: View {
    @AppStorage(Integrations.liveActivities) private var liveActivities = true

    var body: some View {
        #if !targetEnvironment(macCatalyst)
        CardDivider()
        ToggleRow(title: "Live Activities", subtitle: "Show bots working on the Lock Screen and Dynamic Island",
                  isOn: $liveActivities)
            .onChange(of: liveActivities) { _, isOn in
                if !isOn { LiveActivities.endAll() }
                Task { await AppStore.shared.liveStartChanged() }
            }
        #else
        EmptyView()
        #endif
    }
}
