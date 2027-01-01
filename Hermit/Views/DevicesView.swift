import SwiftUI

/// The devices that hold a key of their own on the computer Hermes runs on. Any of them can be shut out
/// here by itself, which the shared profile keys never allowed.
struct DevicesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var keys: DeviceKeys?
    @State private var note: String?
    @State private var working = false
    @State private var removing: DeviceKeys.Device?
    @AppStorage(Integrations.terminal) private var terminalOn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Devices").font(.system(size: scaled(19)))
                }
                if !store.hasDeviceKey {
                    SettingsCard {
                        Button(action: adopt) {
                            SettingsRow(title: "Give this \(Device.name) its own key",
                                        subtitle: working ? "Working" : "It stops holding the keys every device shares", showsChevron: false)
                        }
                        .buttonStyle(.plain)
                        .disabled(working)
                    }
                }
                if let keys {
                    if keys.devices.isEmpty {
                        Text("No device has a key of its own yet.").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                    } else {
                        SettingsCard {
                            ForEach(Array(keys.devices.enumerated()), id: \.element.id) { index, device in
                                if index > 0 { CardDivider() }
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(device.name ?? "A device").font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                                            Text(seen(device)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                                        }
                                        Spacer(minLength: 8)
                                        if !device.this {
                                            Button("Remove") { removing = device }
                                                .font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(Theme.danger)
                                                .buttonStyle(.plain)
                                        }
                                    }
                                    if keys.mailApproving != nil {
                                        allowance("Send mail and invites", device, isOn: device.mail == true,
                                                  enabled: keys.mailApproving == true, includedIn: device.mailIncludedIn) { api, on in
                                            try await api.allowMail(device: device.id, on)
                                        }
                                    }
                                    if keys.computerApproving != nil {
                                        allowance("Computer", device, isOn: device.computer == true,
                                                  enabled: keys.computerApproving == true, includedIn: device.computerIncludedIn) { api, on in
                                            try await api.allowComputer(device: device.id, on)
                                        }
                                    }
                                    if device.showsTerminal(switchedOn: terminalOn) {
                                        allowance("Terminal", device, isOn: device.terminal == true, enabled: keys.terminalApproving == true) { api, on in
                                            try await api.allowTerminal(device: device.id, on)
                                        }
                                    }
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                            }
                        }
                        SettingsCard {
                            ToggleRow(title: "Only these devices", subtitle: "Your \(Host.name) stops accepting the keys every device shares",
                                      isOn: Binding(get: { keys.only }, set: { only($0) }))
                                .disabled(!store.hasDeviceKey)
                        }
                        if !keys.only, let used = keys.sharedUse() {
                            Text(used).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        }
                    }
                }
                if let note {
                    Text(note).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                }
                if let keys, keys.mailApproving != nil {
                    Text("Send mail and invites lets Send work on a card, from your Google accounts. Bots' own keys can't. " + (
                        keys.mailApproving == true
                            ? "A newly paired device can't send until it's allowed here. One allowed the computer or the terminal can already."
                            : keys.mailNeedsSetup
                            ? "No device is allowed yet. The first is chosen on your \(Host.name): run \(DeviceKeys.mailSetupCommand) there. After that, it can allow the others here."
                            : "Allow this one on a device that already has it, or run \(DeviceKeys.mailSetupCommand) on your \(Host.name)."))
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                }
                if let keys, keys.computerApproving != nil {
                    Text("Computer is your \(Host.name)'s screen, the bot browser, your saved logins, and turning on what Hermit watches. " + (
                        keys.computerApproving == true
                            ? "A newly paired device has none of it until it's allowed here."
                            : keys.computerNeedsSetup
                            ? "No device is allowed yet. The first is chosen on your \(Host.name): run \(DeviceKeys.computerSetupCommand) there. After that, it can allow the others here."
                            : "Allow this one on a device that already has it, or run \(DeviceKeys.computerSetupCommand) on your \(Host.name)."))
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                }
                if terminalOn {
                    Text(keys?.terminalApproving == true
                         ? "The switch beside each device allows the terminal on it. A newly paired device has no terminal until it's allowed here, and you'll get a notification whenever a session opens."
                         : keys?.terminalNeedsSetup == true
                         ? "No device may use the terminal yet. The first is chosen on your \(Host.name): run \(DeviceKeys.terminalSetupCommand) there. After that, it can allow the others here."
                         : "Only a device the terminal is allowed on can allow it on others. Use one of those.")
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.secondary)
                }
                Text("A device with its own key can be removed here without touching the others, which is what to do if one is lost. That ends its notifications too. One paired before these keys existed gets its own the next time it opens an up-to-date Hermit.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .confirmationDialog("Remove \(removing?.name ?? "this device")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let removing { remove(removing) } }
        } message: {
            Text("It will have to be paired again to use Hermit.")
        }
    }

    private func seen(_ device: DeviceKeys.Device) -> String {
        if device.this { return "This \(Device.name)" }
        guard let seen = device.seen else { return "Not used yet" }
        return "Last used " + Date(timeIntervalSince1970: seen).formatted(.relative(presentation: .named))
    }

    private func load() async {
        do {
            keys = try await store.bridgeAPI?.devices()
            note = nil
        } catch let error as APIError where error.status == 404 {
            note = "Your \(Host.name)'s Hermit setup is too old for device keys. Update it in Settings, then try again."
        } catch {
            note = AppStore.friendly(error)
        }
    }

    private func adopt() {
        working = true
        Task {
            do {
                try await store.adoptDeviceKey()
                Haptics.success()
            } catch let error as APIError where error.status == 404 {
                note = "Your \(Host.name)'s Hermit setup is too old for device keys. Update it in Settings, then try again."
            } catch {
                note = AppStore.friendly(error)
            }
            working = false
            await load()
        }
    }

    private func allowance(_ title: String, _ device: DeviceKeys.Device, isOn: Bool, enabled: Bool, includedIn stronger: String? = nil,
                           save: @escaping (HermesAPI, Bool) async throws -> DeviceKeys) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in allow { try await save($0, on) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                if let stronger {
                    Text("Included in \(stronger)").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                }
            }
        }
        .disabled(!enabled || stronger != nil)
        .accessibilityLabel("\(title) on \(device.name ?? "this device")")
    }

    private func allow(_ save: @escaping (HermesAPI) async throws -> DeviceKeys) {
        Task {
            guard let api = store.bridgeAPI else { return }
            do {
                keys = try await save(api)
                Haptics.tap()
                note = nil
            } catch {
                note = AppStore.friendly(error)
            }
        }
    }

    private func remove(_ device: DeviceKeys.Device) {
        Task {
            do { keys = try await store.bridgeAPI?.revokeDevice(device.id) } catch { note = AppStore.friendly(error) }
        }
    }

    private func only(_ on: Bool) {
        Task {
            do { keys = try await store.bridgeAPI?.onlyDeviceKeys(on) } catch { note = AppStore.friendly(error) }
        }
    }
}
