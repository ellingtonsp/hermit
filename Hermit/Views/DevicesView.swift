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
                                        subtitle: working ? "Working" : "So it can be removed by itself. The key opens every bot.", showsChevron: false)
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
                            ToggleRow(title: "Only these devices", subtitle: "Turns off the old keys every device shares. A device that isn't listed here has to pair again.",
                                      isOn: Binding(get: { keys.only }, set: { only($0) }))
                                .disabled(!store.hasDeviceKey)
                        }
                        if keys.computerApproving == false {
                            Text("Once this is on, only a device with Computer on can turn it off again.")
                                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        }
                        if !keys.only, let used = keys.sharedUse() {
                            Text(used).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        }
                    }
                }
                if let note {
                    Text(note).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                }
                if let keys {
                    if keys.mailApproving != nil {
                        permission("Send mail and invites", "Send on a card emails real people from your Google accounts.",
                                   approving: keys.mailApproving == true, needsSetup: keys.mailNeedsSetup, command: DeviceKeys.mailSetupCommand)
                    }
                    if keys.computerApproving != nil {
                        permission("Computer", "Your \(Host.name)'s \(Host.isMac ? "screen, the Android phone, " : "")bot browser and saved logins, and what Hermit watches. Includes sending. A device with Computer on can also change a bot's safety settings, such as turning approvals off or choosing Always Allow, restart Hermes, and choose who may message a bot.",
                                   approving: keys.computerApproving == true, needsSetup: keys.computerNeedsSetup, command: DeviceKeys.computerSetupCommand)
                    }
                    if terminalOn || keys.devices.contains(where: { $0.terminal == true }) {
                        permission("Terminal", "A shell that can reach everything on your \(Host.name). Includes the other two. \(terminalOn ? "You're notified when a session opens, unless \(store.displayName(handle: "default")) is muted." : "Terminal is off in Integrations, so nobody can open it now.")",
                                   approving: keys.terminalApproving == true, needsSetup: keys.terminalNeedsSetup, command: DeviceKeys.terminalSetupCommand)
                    }
                }
                Text("If a device is lost, remove it here. That ends its notifications too and leaves the others alone. Every device here can chat with all your bots. A newly paired one has none of the switches above until you allow it.")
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
            note = "Update the Hermit plugin on your \(Host.name) first."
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
                note = "Update the Hermit plugin on your \(Host.name) first."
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

    /// What one of the switches gives, and how a device gets it from here.
    private func permission(_ name: String, _ gives: String, approving: Bool, needsSetup: Bool, command: String) -> some View {
        let next = approving ? "" : needsSetup
            ? " No device has it yet. Choose the first on your \(Host.name): run \(command) there."
            : " Turn it on from a device that has it, or run \(command) on your \(Host.name)."
        return Text("\(Text(name).fontWeight(.semibold)): \(gives)\(next)")
            .font(.system(size: scaled(13)))
            .foregroundStyle(Theme.secondary)
            .textSelection(.enabled)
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
