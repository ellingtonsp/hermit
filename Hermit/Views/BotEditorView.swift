import SwiftUI

enum BotEditorMode: Identifiable {
    /// A full Hermes bot, with a profile of its own.
    case create
    /// Another conversation with a bot there already is.
    case createSideChat
    case edit(Bot)

    var id: String {
        switch self {
        case .create: "create"
        case .createSideChat: "side-chat"
        case .edit(let bot): bot.id.uuidString
        }
    }
}

struct BotEditorView: View {
    let mode: BotEditorMode
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var shape = AvatarShape.flower
    @State private var color = BotColor.purple
    @State private var profile = ""
    @State private var job = ""
    @State private var saving = false
    @State private var errorText: String?

    private var makesBot: Bool {
        if case .create = mode { return true }
        return false
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var canSave: Bool { !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty }

    private var title: String { isEditing ? "Customize Side Chat" : makesBot ? "New Bot" : "New Side Chat" }

    private var note: String? {
        if isEditing { return nil }
        return makesBot
            ? "A bot with its own settings, memory and model. It starts with \(Bot.displayName(for: "default"))'s model and the key for it. Any other keys and channels are yours to add on your \(Host.name)."
            : "A separate conversation with a bot you already have. It shares that bot's settings, memory and model."
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    Text(title)
                        .font(.system(size: scaled(17), weight: .medium))
                    HStack {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }.disabled(saving)
                        Spacer()
                    }
                }
                if let note {
                    Text(note)
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                }
                BotAvatar(shape: shape, color: color, size: 130)
                TextField("", text: $name, prompt: Text(makesBot ? "Name your bot" : "Name this chat").foregroundStyle(Theme.tertiary))
                    .font(.system(size: scaled(21), weight: .semibold))
                    .multilineTextAlignment(.center)
                    .frame(height: 56)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.hairline))
                if makesBot {
                    TextField("", text: $job, prompt: Text("What should it do?").foregroundStyle(Theme.tertiary), axis: .vertical)
                        .font(.system(size: scaled(16)))
                        .lineLimit(3...8)
                        .padding(14)
                        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.hairline))
                        .accessibilityLabel("What it should do")
                }
                shapeGrid
                colorGrid
                if !isEditing && !makesBot && store.pairedProfiles.count > 1 {
                    Picker("Chat with", selection: $profile) {
                        ForEach(store.pairedProfiles, id: \.self) { Text(Bot.displayName(for: $0)).tag($0) }
                    }
                    .tint(Theme.secondary)
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
                }
                Button(action: save) {
                    Text(isEditing ? "Save" : saving ? "Creating…" : "Create")
                        .font(.system(size: scaled(18), weight: .medium))
                        .foregroundStyle(Theme.pillText.opacity(canSave ? 1 : 0.6))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Theme.pill.opacity(canSave ? 1 : 0.5), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
            .padding(20)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .presentationDetents([.large])
        .presentationCornerRadius(40)
        .interactiveDismissDisabled(saving)
        .onAppear {
            if case .edit(let bot) = mode {
                name = bot.name
                shape = bot.shape
                color = bot.color
            }
            profile = store.pairedProfiles.first ?? ""
        }
    }

    private var shapeGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
            ForEach(AvatarShape.allCases, id: \.self) { option in
                Button { shape = option } label: {
                    BotAvatar(shape: option, color: color, size: 40)
                        .padding(7)
                        .overlay(Circle().stroke(Theme.secondary, lineWidth: option == shape ? 2 : 0))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.rawValue)
            }
        }
    }

    private var colorGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 16) {
            ForEach(BotColor.allCases, id: \.self) { option in
                Button { color = option } label: {
                    Circle()
                        .fill(option.value)
                        .frame(width: 30, height: 30)
                        .padding(5)
                        .overlay(Circle().stroke(Theme.secondary, lineWidth: option == color ? 2 : 0))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.rawValue)
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if case .edit(var bot) = mode {
            bot.name = trimmed
            bot.shape = shape
            bot.color = color
            bot.customLook = true
            store.upsert(bot)
            store.chat(for: bot).applyBot(bot)
        } else if makesBot {
            saving = true
            errorText = nil
            Task {
                defer { saving = false }
                do {
                    try await store.createBot(name: trimmed, job: job.trimmingCharacters(in: .whitespacesAndNewlines),
                                              shape: shape, color: color)
                    Haptics.success()
                    dismiss()
                } catch {
                    errorText = AppStore.friendly(error)
                }
            }
            return
        } else {
            store.upsert(Bot(profile: profile, name: trimmed, shape: shape, color: color, sideChat: true))
        }
        dismiss()
    }
}
