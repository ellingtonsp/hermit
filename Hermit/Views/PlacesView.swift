import SwiftUI

/// Settings → Integrations → Saved places: the circles this device watches for Places. A place is saved where
/// the device is now, under a name the owner picks.
struct PlacesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var places = Places.shared
    @State private var name = ""
    @State private var adding = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Saved places").font(.system(size: scaled(19)))
                    if adding { ProgressView() }
                }
                note("Hermit records when you arrive at or leave these, and doesn't track where you go in between. Turn Places on in Watching for Tidings to use them, and choose there which bots may read them.")
                if !places.canMonitor {
                    note("This \(Device.name) can't watch places, so nothing will be noticed here.")
                } else if !places.canWatch {
                    SettingsCard {
                        Button {
                            places.requestAccess()
                        } label: {
                            SettingsRow(title: "Allow location Always",
                                        subtitle: "Needed to notice arriving while Hermit is closed. If nothing appears, change it in the Settings app, under Hermit, Location.")
                        }
                        .buttonStyle(.plain)
                    }
                }
                SettingsCard {
                    HStack(spacing: 10) {
                        TextField("Name, such as Home or Gym", text: $name)
                            .font(.system(size: scaled(16)))
                            .submitLabel(.done)
                            .onSubmit { Task { await add() } }
                        Button("Save here") { Task { await add() } }
                            .font(.system(size: scaled(15), weight: .semibold))
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || adding
                                      || places.saved.count >= Places.maxPlaces)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                }
                if !places.saved.isEmpty {
                    SettingsCard {
                        ForEach(places.saved) { place in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name).font(.system(size: scaled(16)))
                                    if places.current == place.name {
                                        Text("You're here").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                    }
                                }
                                Spacer()
                                Button {
                                    Task {
                                        await places.remove(place)
                                        await store.sendDeviceData(now: true)
                                    }
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(Theme.danger)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(place.name)")
                            }
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            if place.id != places.saved.last?.id { CardDivider() }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { places.refreshAuthorization() }
    }

    private func add() async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !adding else { return }
        adding = true
        errorText = nil
        defer { adding = false }
        guard let here = await places.here() else {
            errorText = "Hermit couldn't tell where you are. Allow location for Hermit in the Settings app."
            return
        }
        await places.add(trimmed, at: here)
        name = ""
        await store.startDeviceSources()
        await store.sendDeviceData(now: true)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }
}
