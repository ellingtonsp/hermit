import SwiftUI

enum BotEditorMode: Identifiable {
    case create
    case edit(Bot)

    var id: String {
        switch self {
        case .create: "create"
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

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    Text(isEditing ? "Customize Bot" : "Create New Bot")
                        .font(.system(size: scaled(17), weight: .medium))
                    HStack {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Spacer()
                    }
                }
                BotAvatar(shape: shape, color: color, size: 130)
                TextField("", text: $name, prompt: Text("Name your Bot").foregroundStyle(Theme.tertiary))
                    .font(.system(size: scaled(21), weight: .semibold))
                    .multilineTextAlignment(.center)
                    .frame(height: 56)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.hairline))
                shapeGrid
                colorGrid
                if !isEditing && store.pairedProfiles.count > 1 {
                    Picker("Hermes profile", selection: $profile) {
                        ForEach(store.pairedProfiles, id: \.self) { Text(Bot.displayName(for: $0)).tag($0) }
                    }
                    .tint(Theme.secondary)
                }
                Button(action: save) {
                    Text(isEditing ? "Save" : "Create")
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
        } else {
            store.upsert(Bot(profile: profile, name: trimmed, shape: shape, color: color, sideChat: true))
        }
        dismiss()
    }
}
