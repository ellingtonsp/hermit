import SwiftUI

/// What a slash command printed, shown as the chat would show it.
struct CommandResultSheet: View {
    let result: CommandResult
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                MarkdownText(text: result.text)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .background(Theme.background)
            .navigationTitle(result.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = result.text
                        Haptics.tap()
                        copied = true
                    }
                }
            }
        }
        .foregroundStyle(Theme.primary)
    }
}

/// What is filling this chat's memory, with the way to make room.
struct ContextSheet: View {
    let chat: ChatModel
    @Environment(\.dismiss) private var dismiss
    @State private var breakdown: ContextBreakdown?
    @State private var errorText: String?
    @State private var confirmCompact = false
    @State private var compacting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let breakdown {
                        summary(breakdown)
                        SettingsCard {
                            let rows = breakdown.categories.filter { ($0.tokens ?? 0) > 0 }
                            ForEach(rows) { row in
                                HStack {
                                    Text(row.label ?? "Other").font(.system(size: scaled(17)))
                                    Spacer()
                                    Text(Self.count(row.tokens ?? 0)).font(.system(size: scaled(15)).monospacedDigit()).foregroundStyle(Theme.secondary)
                                }
                                .padding(.horizontal, 18).padding(.vertical, 12)
                                if row.id != rows.last?.id { CardDivider() }
                            }
                        }
                        Button {
                            confirmCompact = true
                        } label: {
                            Group {
                                if compacting { ProgressView().tint(Theme.pillText) } else { Text("Compact This Chat").font(.system(size: scaled(17), weight: .medium)) }
                            }
                            .foregroundStyle(Theme.pillText)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Theme.pill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(compacting || chat.isRunning)
                        Text("Compacting has the bot replace the older part of this chat with a summary, so there is room to keep going. Your messages stay in All Conversations.")
                            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    } else if let errorText {
                        Text(errorText).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle("Context")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Compact this chat?", isPresented: $confirmCompact, titleVisibility: .visible) {
                Button("Compact") {
                    compacting = true
                    Task {
                        await chat.runCommand("/compress")
                        compacting = false
                        dismiss()
                    }
                }
            } message: {
                Text("The bot summarizes the older part of the chat. This can take a minute and can't be undone.")
            }
        }
        .foregroundStyle(Theme.primary)
        .task {
            do { breakdown = try await chat.contextBreakdown() }
            catch let error as APIError where error.status == 404 { errorText = "Your \(Host.name)'s Hermit setup is too old to show this. Update it in Settings." }
            catch { errorText = AppStore.friendly(error) }
        }
    }

    private func summary(_ breakdown: ContextBreakdown) -> some View {
        // Hermes reports zero for both until the bot has answered once since it last restarted.
        let reported = (breakdown.max ?? 0) > 0 ? breakdown.percent : nil
        let percent = reported ?? chat.contextPercent
        let used = breakdown.categories.reduce(0) { $0 + ($1.tokens ?? 0) }
        return VStack(alignment: .leading, spacing: 8) {
            if let percent {
                Text("\(percent)% full").font(.system(size: scaled(28), weight: .semibold))
                ProgressView(value: Double(min(max(percent, 0), 100)), total: 100).tint(percent >= 85 ? Theme.danger : Theme.primary)
            } else {
                Text("About \(Self.count(used)) tokens in use").font(.system(size: scaled(24), weight: .semibold))
            }
            if let max = breakdown.max, max > 0 {
                Text("Room for about \(Self.count(max)) tokens").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 4)
    }

    static func count(_ tokens: Int) -> String {
        tokens >= 1_000_000 ? String(format: "%.1fM", Double(tokens) / 1_000_000)
            : tokens >= 1000 ? "\(tokens / 1000)K" : "\(tokens)"
    }
}

/// Matching commands above the composer while a slash command is being typed.
struct SlashSuggestions: View {
    let commands: [SlashCommand]
    let pick: (SlashCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(commands) { command in
                Button { pick(command) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(command.name).font(.system(size: scaled(15), weight: .medium, design: .monospaced)).foregroundStyle(Theme.primary)
                        Text(command.description).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Above the composer while your last message is being rewritten.
struct ReplacingStrip: View {
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Editing your last message").font(.system(size: scaled(14), weight: .medium))
                Text("Sending replaces it and the bot's reply.").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
            Spacer(minLength: 8)
            Button(action: cancel) {
                Image(systemName: "xmark").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.secondary)
                    .frame(width: 26, height: 26).background(Theme.fill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Keep the original message")
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
