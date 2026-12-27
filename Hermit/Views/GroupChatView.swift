import Observation
import SwiftUI

@MainActor
@Observable
final class GroupChatModel {
    let room: GroupRoom
    private(set) var events: [GroupEvent] = []
    private(set) var working: [String] = []
    var errorText: String?
    private let api: HermesAPI?

    init(room: GroupRoom, api: HermesAPI?) {
        self.room = room
        self.api = api
    }

    var messages: [GroupEvent] {
        events.filter { $0.kind.hasPrefix("message.") && !($0.text ?? "").isEmpty }
    }

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    private func refresh() async {
        guard let fresh = try? await api?.groupLog(room.id, since: events.last?.seq ?? 0), !fresh.isEmpty else { return }
        let seen = Set(events.map(\.seq))
        let added = fresh.filter { !seen.contains($0.seq) }
        events += added
        if added.contains(where: { $0.kind == "message.member" }) { Haptics.card() }
        var active = Set<String>()
        for event in events {
            guard let member = event.member else { continue }
            if event.kind == "turn.started" { active.insert(member) }
            if event.kind == "turn.settled" || event.kind == "message.member" { active.remove(member) }
        }
        working = active.sorted()
    }

    /// True once the Mac has the message. Otherwise `errorText` says why, for the words to go back in the box.
    func send(_ text: String) async -> Bool {
        do {
            guard let api else { throw APIError(status: 0, message: "Connect to Hermes first.") }
            try await api.sendToGroup(room.id, text: text)
            errorText = nil
            Task { await refresh() }
            return true
        } catch {
            errorText = Delivery(error) == .unsure ? "No answer from your \(Host.name), so this may already be in the group. Check before sending it again."
                : AppStore.friendly(error)
            return false
        }
    }

    /// Ends the group for everyone. True only when the Mac did it.
    func disband() async -> Bool {
        do {
            guard let api else { throw APIError(status: 0, message: "Connect to Hermes first.") }
            try await api.groupAction(room.id, "disband")
            return true
        } catch {
            errorText = AppStore.friendly(error)
            return false
        }
    }

    func stop() { Task { try? await api?.groupAction(room.id, "stop") } }
}

struct GroupChatView: View {
    @Environment(\.besideList) private var besideList
    let room: GroupRoom
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: GroupChatModel?
    @State private var draft = ""
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var confirmDisband = false
    @AppStorage("returnSends") private var returnSends = Device.isMac

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Color.clear.frame(height: 70)
                    if model?.messages.isEmpty == true { emptyState }
                    ForEach(model?.messages ?? []) { message($0) }
                    if let model, !model.working.isEmpty { workingRow(model.working) }
                    if let error = model?.errorText {
                        Text(error).font(.system(size: scaled(13))).foregroundStyle(Theme.danger)
                    }
                }
                .padding(.horizontal, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollPosition($position)
            .scrollDismissesKeyboard(.interactively)
            header
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            let created = GroupChatModel(room: room, api: store.pairedProfiles.first.flatMap { store.api(for: $0) })
            model = created
            await created.poll()
        }
        .onChange(of: model?.events.count) {
            withAnimation(.easeOut(duration: 0.2)) { position.scrollTo(edge: .bottom) }
        }
        .confirmationDialog("End this group for everyone?", isPresented: $confirmDisband, titleVisibility: .visible) {
            Button("End Group", role: .destructive) {
                Task {
                    guard await model?.disband() == true else { return Haptics.warning() }
                    store.removeGroup(room)
                    dismiss()
                }
            }
        }
    }

    private func sendDraft() {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let model else { return }
        Haptics.tap()
        let text = draft
        draft = ""
        Task {
            guard await !model.send(text) else { return }
            // Before anything typed meanwhile, so neither is lost.
            draft = draft.isEmpty ? text : text + "\n" + draft
            Haptics.warning()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            GroupFaces(members: room.members, size: 46).frame(width: 90, height: 80)
            Text("Everyone here can see what you send. Use @ to ask someone directly.")
                .font(.system(size: scaled(14)))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 180)
        .padding(.horizontal, 30)
    }

    private var header: some View {
        HStack {
            if besideList {
                SidebarToggle()
            } else {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
            }
            Spacer()
            HStack(spacing: 8) {
                HStack(spacing: -7) {
                    ForEach(room.members.prefix(4), id: \.self) { TeammateFace(handle: $0, size: 24) }
                }
                Text(room.name).font(.system(size: scaled(17), weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .glass(Capsule())
            Spacer()
            Menu {
                Button("Stop", systemImage: "stop") { model?.stop() }
                Button("End Group", systemImage: "xmark.circle", role: .destructive) { confirmDisband = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: scaled(18), weight: .medium))
                    .frame(width: 46, height: 46)
                    .glass(Circle())
            }
            .accessibilityLabel("More")
        }
        .foregroundStyle(Theme.primary)
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    @ViewBuilder
    private func message(_ event: GroupEvent) -> some View {
        if event.kind == "message.user" {
            HStack {
                Spacer(minLength: 48)
                Text(event.text ?? "")
                    .font(.system(size: scaled(17)))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(Theme.userBubble, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .foregroundStyle(Theme.primary)
        } else {
            HStack(alignment: .top, spacing: 8) {
                TeammateFace(handle: event.member ?? "", size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.displayName(handle: event.member ?? ""))
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.leading, 6)
                    MarkdownText(text: event.text ?? "")
                        // A file a teammate names is in that teammate's folder.
                        .environment(\.fileBot, store.bots.first { $0.profile == AppStore.profile(handle: event.member ?? "") })
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                Spacer(minLength: 20)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .bottomLeading)))
        }
    }

    private func workingRow(_ members: [String]) -> some View {
        HStack(spacing: 6) {
            ForEach(members, id: \.self) { TeammateFace(handle: $0, size: 20) }
            Text(members.count == 1 ? "\(store.displayName(handle: members[0])) is thinking" : "\(members.count) thinking")
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.leading, 6)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(room.members, id: \.self) { member in
                        Button {
                            Haptics.step()
                            draft += (draft.isEmpty || draft.hasSuffix(" ") ? "" : " ") + "@\(member) "
                        } label: {
                            TeammateFace(handle: member, size: 28)
                        }
                        .buttonStyle(.pressable(0.88))
                        .accessibilityLabel("Mention \(store.displayName(handle: member))")
                    }
                }
                .padding(.horizontal, 28)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message \(room.name)", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .font(.system(size: scaled(17)))
                    .padding(.vertical, 8)
                    .padding(.leading, 10)
                    // With a keyboard: Command-Return always sends, Return sends when that's the setting, and
                    // Shift-Return starts a new line.
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.command) || (returnSends && press.modifiers.isEmpty) else { return .ignored }
                        sendDraft()
                        return .handled
                    }
                Button {
                    sendDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: scaled(17), weight: .semibold))
                        .foregroundStyle(Theme.pillText)
                        .frame(width: 38, height: 38)
                        .background(Theme.pill, in: Circle())
                }
                .buttonStyle(.pressable(0.88))
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send")
            }
            .padding(6)
            .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 24)
        }
        .padding(.bottom, 6)
    }
}

struct NewGroupView: View {
    let onCreate: (GroupRoom) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selected: Set<String> = []
    @State private var creating = false
    @State private var errorText: String?

    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (2...6).contains(selected.count) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    Text("New Group").font(.system(size: scaled(17), weight: .medium))
                    HStack {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Spacer()
                    }
                }
                TextField("", text: $name, prompt: Text("Name your group").foregroundStyle(Theme.tertiary))
                    .font(.system(size: scaled(21), weight: .semibold))
                    .multilineTextAlignment(.center)
                    .frame(height: 56)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text("Pick 2 to 6 bots").font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 16) {
                    ForEach(store.pairedProfiles, id: \.self) { profile in
                        Button {
                            Haptics.step()
                            if !selected.insert(profile).inserted { selected.remove(profile) }
                        } label: {
                            VStack(spacing: 5) {
                                TeammateFace(handle: profile, size: 54)
                                    .padding(4)
                                    .overlay(Circle().stroke(Theme.primary, lineWidth: selected.contains(profile) ? 2 : 0))
                                Text(store.displayName(handle: profile))
                                    .font(.system(size: scaled(12)))
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                Button(action: create) {
                    Text(creating ? "Creating" : "Create")
                        .font(.system(size: scaled(18), weight: .medium))
                        .foregroundStyle(Theme.pillText.opacity(canCreate ? 1 : 0.6))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Theme.pill.opacity(canCreate ? 1 : 0.5), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canCreate || creating)
            }
            .padding(20)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .presentationCornerRadius(40)
    }

    private func create() {
        guard let api = store.pairedProfiles.first.flatMap({ store.api(for: $0) }) else {
            errorText = "Connect to Hermes first."
            return
        }
        creating = true
        Task {
            defer { creating = false }
            do {
                let room = try await api.createGroup(name: name.trimmingCharacters(in: .whitespaces),
                                                     members: store.pairedProfiles.filter(selected.contains))
                store.addGroup(room)
                Haptics.success()
                dismiss()
                onCreate(room)
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}
