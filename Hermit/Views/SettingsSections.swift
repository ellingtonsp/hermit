import SwiftUI

// Settings cards that gather a few switches by what they're about: bots, cards, features and voice. Each keeps
// its own switches and tells the Mac when one it enforces changes.

/// Who your bots are and what they can reach.
struct BotsSettingsCard: View {
    let model: String?
    let enabledTools: Int?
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
                SettingsRow(title: "Tools and skills", subtitle: "What your bots can use and have learned",
                            value: enabledTools.map(String.init))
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
            ToggleRow(title: "Confirm before dismissing", subtitle: "Ask before marking a decision card as not needed. Turn off to dismiss with one tap on this device.",
                      isOn: $confirmDismissal)
            CardDivider()
            NavigationLink { CardDesignsView() } label: {
                SettingsRow(title: "Card designs", subtitle: "Layouts your bots made for their cards")
            }
            CardDivider()
            ToggleRow(title: "Card covers and colors", subtitle: "Covers, icons and colors your bots pick for their cards. Turn off for plain cards on this device.",
                      isOn: $look)
            CardDivider()
            NavigationLink { BarAndAppsSettingsView() } label: {
                SettingsRow(title: "Status bars and mini apps", subtitle: "What each bot pins and runs for you")
            }
            CardDivider()
            ToggleRow(title: "Information cards", subtitle: "Bots show numbers, lists, finished work and what routines found as cards you can act on, not only drafts and questions",
                      isOn: $infoCards, held: "infoCards")
            CardDivider()
            ToggleRow(title: "Card helpers", subtitle: "A tap on a busy bot's card runs alongside it and reports back, so you needn't wait",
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
            ToggleRow(title: "Images in chat", subtitle: "Pictures a bot sends show in its message", isOn: $images)
                .onChange(of: images) { AutoLinks.refresh() }
            CardDivider()
            ToggleRow(title: "Suggested messages", subtitle: "After a reply, the empty box offers what you might send next. Press space to use it, or type over it. Each bot has its own switch too.",
                      isOn: $nextMessage, held: "nextMessage")
            if nextMessage { NextMessageModelRow() }
            CardDivider()
            ProjectsSettingsRows()
            CardDivider()
            NavigationLink { TidingsSettingsView() } label: {
                SettingsRow(title: "Tidings", subtitle: "Suggestions drawn from the chats you allow",
                            value: store.tidingsOn ? "On" : "Off")
            }
            CardDivider()
            NavigationLink { MorningBriefView() } label: {
                SettingsRow(title: "Morning brief", subtitle: "Your day, written each morning, with a call to talk it through")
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
                SettingsRow(title: "Watching", subtitle: "What Hermit may keep an eye on without being asked")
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
        ToggleRow(title: "Projects", subtitle: "Preview: cards about the same thing, such as a trip or a deal, gather into areas and projects",
                  isOn: $projects, held: "subjects")
            .onChange(of: projects) { store.syncIntegrations(changed: ["subjects"]) }
        if projects {
            CardDivider()
            ToggleRow(title: "Next steps", subtitle: "Each project's page suggests what to do next, even if that's to archive it. Nothing happens until you tap.",
                      isOn: $nextStep, held: "nextStep")
                .onChange(of: nextStep) { store.syncIntegrations(changed: ["nextStep"]) }
            CardDivider()
            ToggleRow(title: "Prepared work", subtitle: "Replies, calendar time and record changes, ready to approve in your projects. Nothing is sent until you tap.",
                      isOn: $prepareWork, held: "prepareWork")
                .onChange(of: prepareWork) { store.syncIntegrations(changed: ["prepareWork"]) }
            CardDivider()
            ToggleRow(title: "Refresh project pages", subtitle: "Each morning, and during the day after something new comes in. Covers projects in Focus and Active.",
                      isOn: $pageRefresh, held: "pageRefresh")
                .onChange(of: pageRefresh) { store.syncIntegrations(changed: ["pageRefresh"]) }
            CardDivider()
            NavigationLink { FinderSettingsView() } label: {
                SettingsRow(title: "Find projects", subtitle: "Suggests projects from the chats you choose", value: nil)
            }
            .buttonStyle(.plain)
        }
    }
}

/// The same controls on a page of their own, for a way in from somewhere other than Settings.
struct ProjectsSettingsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Projects")
                SettingsCard { ProjectsSettingsRows() }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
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
            ToggleRow(title: "Calls on the \(Host.name)", subtitle: "Hermes's own voice and a model on your \(Host.name) can carry calls",
                      isOn: $macCalls, held: "macCalls")
            CardDivider()
            ToggleRow(title: "Dictation on the \(Host.name)", subtitle: "Hermes's own speech-to-text on your \(Host.name) can write out what you dictate",
                      isOn: $macDictation, held: "macDictation")
            CardDivider()
            ToggleRow(title: "Tidy dictation", subtitle: "When you stop, a model on your \(Host.name) fixes punctuation and the corrections you said out loud",
                      isOn: $dictationTidy, held: "dictationTidy")
        }
        .onChange(of: macCalls) { store.syncIntegrations(changed: ["macCalls"]) }
        .onChange(of: macDictation) { store.syncIntegrations(changed: ["macDictation"]) }
        .onChange(of: dictationTidy) { store.syncIntegrations(changed: ["dictationTidy"]) }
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
