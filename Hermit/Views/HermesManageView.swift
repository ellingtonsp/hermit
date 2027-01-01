import SwiftUI

/// "Restart when idle" on the Hermes page, and how a restart is going. It follows one that any device asked for.
struct HermesRestartSection: View {
    let looks: Int
    let name: (String) -> String
    let cameBack: () -> Void

    @Environment(AppStore.self) private var store
    @State private var restart: HermesRestart?
    /// Why this device can't, in the bridge's words.
    @State private var refused: String?
    @State private var problem: String?
    @State private var asking = false
    @State private var sending = false
    /// Goes up with each request, so following starts over at its own pace instead of after a long wait.
    @State private var sent = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let restart, restart.hasSomething {
                let status = restart.status { name($0.profile) }
                if status != nil || restart.can {
                    SettingsCard {
                        if let status { row(status) }
                        if status != nil, restart.waiting || restart.can { CardDivider() }
                        if restart.waiting {
                            button("Cancel restart", color: Theme.primary) { send(cancel: true) }
                        } else if restart.can {
                            button("Restart when idle", color: Theme.primary) { asking = true }
                        }
                    }
                    .confirmationDialog("Restart Hermes when it's idle?", isPresented: $asking, titleVisibility: .visible) {
                        Button("Restart when idle") { send(cancel: false) }
                    } message: {
                        Text(restart.warning(name: name))
                    }
                }
                if let cannot = restart.cannot, !restart.going {
                    quiet(restart.command == nil ? cannot : "\(cannot) Running this on your \(Host.name) restarts it, though it can interrupt a bot that's working.")
                    if let command = restart.command { CommandBox(command: command) }
                }
            }
            if let refused { quiet(refused) }
            if let problem { Text(problem).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).padding(.horizontal, 4) }
        }
        .task(id: looks + sent) { await follow() }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }

    private func row(_ status: HermesHealth.Step) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(status.title).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
            Text(status.detail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            if let command = status.command { CommandBox(command: command).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }

    private func button(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: scaled(18))).foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.vertical, 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    /// Looks now, and goes on looking while the page is open. An answer that doesn't come leaves the last one showing: the
    /// bridge keeps going either way.
    private func follow() async {
        guard let api = store.bridgeAPI else { return }
        while !Task.isCancelled {
            do {
                let found = try await api.hermesRestart()
                refused = nil
                show(found)
            } catch let error as APIError where error.status == 403 {
                refused = error.message
                restart = nil
            } catch {}
            try? await Task.sleep(for: restart?.lookAgain ?? .seconds(30))
        }
    }

    private func show(_ found: HermesRestart?) {
        let was = restart?.stage
        restart = found
        if let was, was != "back", found?.stage == "back" { cameBack() }
    }

    private func send(cancel: Bool) {
        guard let api = store.bridgeAPI, !sending else { return }
        sending = true
        problem = nil
        Task {
            do { show(try await api.restartHermes(cancel: cancel)) } catch {
                problem = AppStore.friendly(error)
            }
            sending = false
            sent += 1
        }
    }
}

/// People who message a bot from another app: who is waiting to be let in, and who already may.
struct HermesPeopleSection: View {
    let looks: Int
    let name: (String) -> String

    private struct Question: Equatable {
        let person: HermesPeople.Person
        let approve: Bool
    }

    @Environment(AppStore.self) private var store
    @State private var people: HermesPeople?
    @State private var question: Question?
    @State private var answering: String?
    /// How the last approval or removal went.
    @State private var note: String?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let people, people.known {
                list("Waiting to message a bot", people.waiting, approve: true)
                if people.waiting.isEmpty { quiet("Nobody is waiting to message a bot.") }
                if !people.allowed.isEmpty { list("Allowed to message a bot", people.allowed, approve: false) }
                if let unread = people.unread, !unread.isEmpty { quiet("Couldn't read who may message \(HermesHealth.list(unread.map(name))).") }
            }
            if let problem { quiet(problem) }
            if let note { quiet(note) }
        }
        .task(id: looks) { await load() }
        .confirmationDialog(words?.title ?? "", isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
                            titleVisibility: .visible, presenting: question) { asked in
            Button(asked.approve ? "Approve" : "Remove", role: asked.approve ? nil : .destructive) { send(asked) }
        } message: { asked in
            Text(words(asked).detail)
        }
    }

    private var words: (title: String, detail: String)? { question.map { words($0) } }

    private func words(_ asked: Question) -> (title: String, detail: String) {
        let bot = name(asked.person.profile)
        return asked.approve ? asked.person.approving(bot: bot) : asked.person.removing(bot: bot)
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }

    @ViewBuilder private func list(_ title: String, _ some: [HermesPeople.Person], approve: Bool) -> some View {
        if !some.isEmpty {
            Text(title).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
            SettingsCard {
                ForEach(Array(some.enumerated()), id: \.element.id) { index, person in
                    if index > 0 { CardDivider() }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(person.shownName).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                            Text(person.line(bot: name(person.profile), waiting: approve)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Button(approve ? "Approve" : "Remove") { question = Question(person: person, approve: approve) }
                            .font(.system(size: scaled(15), weight: .semibold))
                            .foregroundStyle(approve ? Color.accentColor : Theme.danger)
                            .buttonStyle(.plain)
                            .disabled(answering != nil)
                            .accessibilityLabel("\(approve ? "Approve" : "Remove") \(person.shownName)")
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                }
            }
        }
    }

    private func load() async {
        guard let api = store.bridgeAPI else { return }
        do {
            people = try await api.hermesPeople()
            problem = nil
        } catch let error as APIError where error.status == 403 {
            people = nil  // the restart above says why
            problem = nil
        } catch {
            guard !Task.isCancelled else { return }
            people = nil
            // When nothing answers, the top of the page already says so.
            problem = error is URLError ? nil : "Couldn't see who may message your bots. \(AppStore.friendly(error))"
        }
    }

    private func send(_ asked: Question) {
        guard let api = store.bridgeAPI, answering == nil else { return }
        answering = asked.person.id
        note = nil
        let bot = name(asked.person.profile)
        Task {
            do {
                let still = try await api.answerPerson(asked.person, approve: asked.approve)
                note = asked.approve ? "\(asked.person.shownName) can message \(bot) now." : HermesPeople.removed(still, bot: bot)
            } catch {
                note = AppStore.friendly(error)
            }
            await load()
            answering = nil
        }
    }
}
