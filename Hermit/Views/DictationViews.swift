import SwiftUI

/// Above the composer while dictating, with any engine: a waveform that follows your voice and how long it's
/// been listening, then a quiet note while the words are finished, read over and tidied. It says when the
/// microphone hears nothing at all, and where the sound went when it moves to AirPods. After a tidy, Undo puts
/// the words back as they were said, for a few seconds.
struct DictationBar: View {
    let dictation: DictationController

    var body: some View {
        let showing = dictation.isBusy || dictation.tidied != nil
        ZStack(alignment: .topTrailing) {
            if showing {
                HStack(spacing: 8) {
                    if dictation.phase == .listening {
                        DictationWave(levels: dictation.levels, quiet: dictation.cantHear)
                    } else if dictation.isBusy {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "sparkles").font(.system(size: scaled(12), weight: .medium))
                    }
                    Text(dictation.label)
                        .foregroundStyle(dictation.cantHear ? Theme.danger : Theme.secondary)
                    if dictation.phase == .listening, let since = dictation.startedAt {
                        Text(since, style: .timer)
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondary.opacity(0.75))
                    }
                    if dictation.tidied != nil, !dictation.isBusy {
                        Button("Undo") { dictation.undoTidy() }
                            .font(.system(size: scaled(13), weight: .semibold))
                            .foregroundStyle(Theme.primary)
                            .accessibilityLabel("Undo tidying")
                    }
                }
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .glass(Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                .accessibilityElement(children: .combine)
            }
        }
        .allowsHitTesting(dictation.tidied != nil)
        .animation(.easeOut(duration: 0.25), value: showing)
    }
}

/// Bars that rise with your voice, newest on the right.
struct DictationWave: View {
    let levels: [Double]
    var quiet = false

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(quiet ? Theme.secondary.opacity(0.5) : Theme.danger)
                    .frame(width: 2, height: 3 + 13 * levels[index])
            }
        }
        .frame(height: 16)
        .animation(.linear(duration: 0.066), value: levels)
        .accessibilityHidden(true)
    }
}

/// Which engine the Dictate button uses, and the Whisper models on this device.
struct DictationSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DictationEngine.key) private var engine = DictationEngine.apple.rawValue
    @AppStorage(Integrations.macDictation) private var macDictation = true
    @AppStorage(StretchDictation.liveKey) private var live = true
    @State private var library = WhisperLibrary.shared
    @State private var mac: DictationStatus?
    @State private var macUnknown: String?
    @State private var deleting: WhisperModel?

    private var api: HermesAPI? { store.pairedProfiles.first.flatMap { store.api(for: $0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                SettingsCard {
                    option(.apple, note: nil)
                    CardDivider()
                    option(.mac, note: macNote, locked: macLocked)
                    CardDivider()
                    option(.whisper, note: library.installed.isEmpty ? "Download a model below first" : whisperNote,
                           locked: library.installed.isEmpty)
                }
                SettingsCard {
                    ToggleRow(title: "Words as you speak", subtitle: "With Whisper, what you're saying is written out about once a second, not only when you pause. Uses more battery on long dictations.", isOn: $live)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Whisper models").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 4)
                    SettingsCard {
                        ForEach(WhisperModel.offered) { model in
                            modelRow(model)
                            if model != WhisperModel.offered.last { CardDivider() }
                        }
                    }
                }
                Text("Your \(Host.name) writes out what you say each time you pause, so words land a moment after you stop. Whisper does too, and with Words as you speak on it also writes out the sentence you're in the middle of, so its last word or two can change. Both read the last few sentences over together at a longer pause. With any of them, Stop reads the whole thing over once more, and Tidy dictation, under Voice in Settings, has the model calls use on your \(Host.name) fix punctuation and the corrections you said out loud. Typing while you dictate still works. Nothing downloads until you tap Download, models aren't included in iCloud backups, and they stay on this \(Device.name) until you delete them.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            library.refresh()
            await loadMac()
        }
        .confirmationDialog("Delete \(deleting?.title ?? "this model")?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting { delete(deleting) }
            }
        } message: {
            Text("Frees \(deleting?.size ?? "its space"). You can download it again later.")
        }
    }

    private var chosen: DictationEngine { DictationEngine(rawValue: engine) ?? .apple }

    /// Why the Mac can't write out dictation, once it has said. A Mac that can't be reached right now isn't
    /// locked out, since that may pass.
    private var macNote: String? {
        if !macDictation { return "Switched off under Voice in Settings" }
        if let macUnknown { return macUnknown }
        guard let mac else { return nil }
        if !mac.available { return mac.reason ?? "Not set up yet" }
        if mac.worked == false { return "The last try didn't work. Check Hermes's speech-to-text on your \(Host.name)" }
        return mac.provider.map { DictationEngine.mac.detail + ", with \($0)" }
    }

    private var macLocked: Bool { !macDictation || mac?.available == false }

    private var whisperNote: String? {
        library.chosen.map { DictationEngine.whisper.detail + ". Using \($0.title)" }
    }

    private func loadMac() async {
        guard let api, !store.isDemo else { return macUnknown = "Needs a connection to your \(Host.name)" }
        do {
            mac = try await api.dictationStatus(check: true)
            macUnknown = nil
        } catch let error as APIError where error.status == 404 {
            macUnknown = "Update the Hermit plugin on your \(Host.name) first"
            mac = DictationStatus(available: false, reason: macUnknown, provider: nil)
        } catch {
            macUnknown = "Can't reach your \(Host.name) right now"
        }
    }

    /// `locked` keeps an engine that can't run from being picked. One already picked stays listed with why.
    private func option(_ option: DictationEngine, note: String?, locked: Bool = false) -> some View {
        Button {
            Haptics.step()
            engine = option.rawValue
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.title).font(.system(size: scaled(18)))
                        .foregroundStyle(locked && chosen != option ? Theme.secondary : Theme.primary)
                    Text(note ?? option.detail)
                        .font(.system(size: scaled(14)))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                if chosen == option {
                    Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked && chosen != option)
    }

    private func modelRow(_ model: WhisperModel) -> some View {
        let state = library.states[model.id] ?? .absent
        let inUse = state == .installed && library.chosen == model
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.title).font(.system(size: scaled(17)))
                Group {
                    switch state {
                    case .failed(let reason): Text(reason).foregroundStyle(Theme.danger)
                    case .preparing: Text("Setting up for this \(Device.name). The first time takes a while")
                    case .downloading(let done): Text("\(Int(done * 100))% of \(model.size)")
                    case .installed: Text(inUse ? "In use · \(model.size)" : "\(model.detail) · \(model.size)")
                    case .absent: Text("\(model.detail) · \(model.size)")
                    }
                }
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
            }
            Spacer()
            switch state {
            case .absent, .failed:
                Button("Download") {
                    Haptics.step()
                    library.download(model)
                }
                .font(.system(size: scaled(15), weight: .medium))
            case .downloading(let done):
                ProgressView(value: done).frame(width: 54)
                Button {
                    library.cancel(model)
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: scaled(18))).foregroundStyle(Theme.secondary)
                }
                .accessibilityLabel("Stop downloading")
            case .preparing:
                ProgressView()
            case .installed:
                if inUse { Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold)) }
                Button {
                    deleting = model
                } label: {
                    Image(systemName: "trash").font(.system(size: scaled(15))).foregroundStyle(Theme.danger)
                }
                .accessibilityLabel("Delete \(model.title)")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture {
            guard state == .installed, !inUse else { return }
            Haptics.step()
            library.choose(model)
        }
    }

    private func delete(_ model: WhisperModel) {
        library.delete(model)
        // With no model left, Whisper can't be the engine. Said here, where it's seen, not at the next dictation.
        if library.installed.isEmpty, chosen == .whisper { engine = DictationEngine.apple.rawValue }
    }
}
