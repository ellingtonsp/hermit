import SwiftUI

/// A bot asks you to type something into a page in the bot browser: a password, a code from a text. What you
/// enter goes from here straight into a tab on the card's site, and the bot only hears that it was entered.
/// The typing happens in a small sheet, not on the card: in the chat, the keyboard moving the list made the
/// field jump under a finger, and a password box needs to hold still for paste.
struct BrowserEntryCardBody: View {
    let entry: RichCard.BrowserEntry
    let answered: Bool
    var decision: String? = nil
    var profile: String? = nil
    var session: String? = nil
    /// What happened: entered, done on the page, or couldn't be done (and why, for the bot).
    let onOutcome: (BrowserEntryOutcome) -> Void
    @State private var showingPage = false
    @State private var typing = false

    private var host: String { URL(string: entry.site)?.host() ?? entry.site }
    /// The step is on the Android phone rather than on a page. The plugin names it with this address.
    private var onPhone: Bool { entry.site == "android://phone" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if entry.takeover == true {
                Label(onPhone ? "Opens the Android phone, for you to do yourself. Your bot waits."
                      : "Opens \(host) in the bot browser, for you to do yourself.", systemImage: "hand.tap.fill")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                if !answered {
                    HStack(spacing: 10) {
                        Button(onPhone ? "Open the phone" : "Open the page") { showingPage = true }
                            .buttonStyle(EntryButtonStyle(primary: true))
                        Button("Done") { onOutcome(.done) }
                            .buttonStyle(EntryButtonStyle(primary: false))
                    }
                }
            } else {
                Label("Typed into \(host) only. Your bot never sees it.", systemImage: "lock.fill")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                // Once entered, the card's own footer says so.
                if !answered {
                    Button {
                        typing = true
                    } label: {
                        Label(entry.secret == true ? "Enter \(entry.label?.lowercased() ?? "password")"
                              : "Enter \(entry.label?.lowercased() ?? "it")", systemImage: "keyboard")
                    }
                    .buttonStyle(EntryButtonStyle(primary: true))
                }
            }
        }
        .fullScreenCover(isPresented: $showingPage) {
            // The card's own tab: opening by site alone picked the first tab there, maybe another bot's.
            NavigationStack {
                if onPhone { AndroidPhoneView() } else { BotBrowserView(site: entry.site, preferredTab: entry.tab) }
            }
            .environment(AppStore.shared)
        }
        .sheet(isPresented: $typing) {
            BrowserEntrySheet(entry: entry, host: host, decision: decision, profile: profile, session: session, onOutcome: { outcome in
                typing = false
                onOutcome(outcome)
            }, openPage: {
                typing = false
                showingPage = true
            })
            .presentationDetents([.height(380), .large])
            .environment(AppStore.shared)
            .presentationDragIndicator(.visible)
        }
    }
}

/// Where the entry is typed: one focused field, with paste and the keyboard's own password and code autofill.
private struct BrowserEntrySheet: View {
    let entry: RichCard.BrowserEntry
    let host: String
    var decision: String? = nil
    var profile: String? = nil
    var session: String? = nil
    let onOutcome: (BrowserEntryOutcome) -> Void
    let openPage: () -> Void
    @State private var text = ""
    @State private var sending = false
    @State private var errorText: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(entry.label ?? (entry.secret == true ? "Password" : "Enter it"))
                .font(.system(size: scaled(18), weight: .semibold))
            Label("Typed into \(host) only. Your bot never sees it.", systemImage: "lock.fill")
                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            // A password or a code the password manager on the computer already has, filled there by name.
            if entry.secret == true || Self.isCode(entry) {
                SavedLoginRows(site: entry.site, tab: entry.tab, profile: profile, code: entry.secret != true,
                               decision: decision, session: session) { _ in onOutcome(.entered) }
            }
            Group {
                if entry.secret == true {
                    SecureField("", text: $text, prompt: Text(entry.label ?? "Password").foregroundStyle(Theme.tertiary))
                        .textContentType(.password)
                } else {
                    TextField("", text: $text, prompt: Text(entry.label ?? "Enter it here").foregroundStyle(Theme.tertiary))
                        .textContentType(.oneTimeCode)
                        // A code card gets the number pad; anything else the full keyboard.
                        .keyboardType(Self.isCode(entry) ? .numberPad : .default)
                }
            }
            .font(.system(size: scaled(18)))
            .foregroundStyle(Theme.primary)
            .tint(Theme.primary)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .focused($focused)
            .submitLabel(.send)
            .onSubmit { Task { await send() } }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if let errorText {
                // Entering didn't work, often because the page moved on. Not a dead end: look at the page, or
                // tell the bot so it can look again instead of waiting on this card.
                Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Open the page", action: openPage).buttonStyle(EntryButtonStyle(primary: false))
                    Button("Tell the bot") { onOutcome(.couldNot(errorText)) }.buttonStyle(EntryButtonStyle(primary: false))
                }
            }
            HStack {
                Spacer()
                Button {
                    Task { await send() }
                } label: {
                    if sending { ProgressView().tint(Theme.pillText) } else { Text("Enter") }
                }
                .buttonStyle(EntryButtonStyle(primary: true))
                .disabled(text.isEmpty || sending)
            }
        }
        .padding(20)
        .foregroundStyle(Theme.primary)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
        .onAppear { focused = true }
    }

    static func isCode(_ entry: RichCard.BrowserEntry) -> Bool {
        let label = (entry.label ?? "").lowercased()
        return ["code", "digit", "otp", "pin"].contains { label.contains($0) }
    }

    private func send() async {
        guard !text.isEmpty, !sending else { return }
        // The Mac refuses anything but a device's own key, and says so.
        guard let api = AppStore.shared.bridgeAPI else {
            errorText = "Pair Hermes first."
            return
        }
        sending = true
        errorText = nil
        defer { sending = false }
        do {
            try await api.browserFill(entry, text: text, decision: decision, profile: profile, session: session)
            text = ""
            onOutcome(.entered)
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

/// How a bot browser card ended, for the bot to hear.
enum BrowserEntryOutcome {
    case entered, done
    case couldNot(String)
}

/// The app's own pill buttons, as on other cards: white on dark, or a quiet fill for the second choice.
struct EntryButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: scaled(16), weight: .semibold))
            .foregroundStyle(primary ? Theme.pillText : Theme.primary)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .background(primary ? Theme.pill : Theme.fill, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
    }
}
