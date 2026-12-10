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
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(device.name ?? "A device").font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                                        Text(seen(device)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    if terminalOn {
                                        Toggle("Terminal", isOn: Binding(get: { device.terminal == true }, set: { allow(device, $0) }))
                                            .labelsHidden()
                                            .disabled(keys.terminalApproving != true)
                                            .accessibilityLabel("Terminal on \(device.name ?? "this device")")
                                    }
                                    if !device.this {
                                        Button("Remove") { removing = device }
                                            .font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(Theme.danger)
                                            .buttonStyle(.plain)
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
                    }
                }
                if let note {
                    Text(note).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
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
                Text("A device with its own key can be removed here without touching the others, which is what to do if one is lost. A device paired before these keys existed keeps working until you give it one or switch on Only these devices.")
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

    private func allow(_ device: DeviceKeys.Device, _ on: Bool) {
        Task {
            do {
                keys = try await store.bridgeAPI?.allowTerminal(device: device.id, on)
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
