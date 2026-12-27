import PhotosUI
import SwiftTerm
import SwiftUI

/// Beside the inbox summary: opens the terminal. A dot shows while a session runs on the Mac.
struct TerminalButton: View {
    let terminal: TerminalStore

    var body: some View {
        Button {
            Haptics.tap()
            terminal.isPresented = true
        } label: {
            Image(systemName: "apple.terminal")
                .font(.system(size: scaled(14), weight: .medium))
                .foregroundStyle(Theme.primary)
                .frame(width: scaledHeight(36), height: scaledHeight(36))
                .glass(Circle())
                .overlay(alignment: .topTrailing) {
                    if terminal.running > 0 {
                        Circle().fill(Color.green).frame(width: 9, height: 9).offset(x: -3, y: 3)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(terminal.running > 0 ? "Terminal, \(terminal.running) running" : "Terminal")
    }
}

/// Sessions and connections, or the session on screen. Closing it leaves every session running.
struct TerminalSheet: View {
    let terminal: TerminalStore
    @State private var editing: TerminalHost?

    var body: some View {
        ZStack {
            if terminal.needsUnlock {
                TerminalLock(terminal: terminal)
            } else if let tab = terminal.activeTab {
                TerminalScreen(terminal: terminal, tab: tab)
                    .transition(.move(edge: .trailing))
            } else {
                TerminalHome(terminal: terminal, editing: $editing)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy, value: terminal.active)
        .sheet(item: $editing) { host in
            ConnectionEditor(terminal: terminal, host: host)
        }
        .task {
            await terminal.refresh()
            // herdr's agents change as they work, so their counts are read again while this is open.
            while !Task.isCancelled {
                await terminal.refreshHerdr()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// Covers the terminal until Face ID passes, when that's asked for in Settings.
private struct TerminalLock: View {
    let terminal: TerminalStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "faceid").font(.system(size: 54, weight: .light)).foregroundStyle(Theme.secondary)
            Text("Terminal is locked").font(.system(size: scaled(19), weight: .medium))
            Button("Unlock") { Task { await terminal.unlock() } }
                .font(.system(size: scaled(16), weight: .semibold))
                .padding(.horizontal, 26).frame(height: 44)
                .glass(Capsule())
                .buttonStyle(.plain)
            Spacer()
            Button("Close") { dismiss() }.foregroundStyle(Theme.secondary).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .task { await terminal.unlock() }
    }
}

private struct TerminalHome: View {
    let terminal: TerminalStore
    @Binding var editing: TerminalHost?
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let error = terminal.errorText {
                        // No device allows itself here: the bridge's own words say where to go, which is
                        // Devices on an allowed device, or the computer for the first.
                        Text(error).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                            .textSelection(.enabled)
                    }
                    if !terminal.tabs.isEmpty {
                        section("Sessions")
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 18) {
                            ForEach(terminal.tabs) { tab in SessionCard(tab: tab) { terminal.active = tab.id } close: { terminal.close(tab) } }
                        }
                    }
                    section("Connections")
                    VStack(spacing: 10) {
                        ForEach(terminal.hosts) { host in
                            ConnectionRow(host: host) {
                                Haptics.tap()
                                Task { await terminal.open(host) }
                            }
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { editing = host }
                                Button("Delete", systemImage: "trash", role: .destructive) { Task { await terminal.delete(host) } }
                            }
                        }
                        Button { editing = TerminalHost() } label: {
                            Label("New Connection", systemImage: "plus")
                                .font(.system(size: scaled(16), weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: scaledHeight(50))
                                .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Connections run from your \(Host.name), with its keys in ~/.ssh. Sessions keep running there while this is closed.")
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.tertiary)
                }
                .padding(Theme.gutter)
            }
            .background(Theme.surface)
            .navigationTitle("Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .refreshable { await terminal.refresh() }
        }
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: scaled(13), weight: .medium))
            .foregroundStyle(Theme.secondary)
    }
}

/// A live look at a session: its last lines, small, on the terminal's own dark ground.
private struct SessionCard: View {
    let tab: TerminalTab
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(tab.preview.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line).lineLimit(1)
                        }
                    }
                    .font(.system(size: 7.5, design: .monospaced))
                    .foregroundStyle(Color(white: 0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(10)
                    .id(tab.version)
                    KindBadge(kind: tab.host.kind).padding(8)
                }
                .frame(height: 150)
                .background(Color(uiColor: TerminalTab.background), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .opacity(tab.ended ? 0.55 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.host.name).font(.system(size: scaled(15), weight: .medium)).lineLimit(1)
                    Text(tab.ended ? "Ended" : tab.muxLine)
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(Theme.primary)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(tab.ended ? "Remove" : "Close Session", systemImage: "xmark", role: .destructive, action: close)
        }
    }
}

private struct KindBadge: View {
    let kind: TerminalHost.Kind

    var body: some View {
        Text(kind.label)
            .font(.system(size: scaled(11), weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(kind == .mosh ? Color.teal.opacity(0.85) : Color.white.opacity(0.18), in: Capsule())
    }
}

private struct ConnectionRow: View {
    let host: TerminalHost
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: host.kind == .local ? "desktopcomputer" : "server.rack")
                    .font(.system(size: scaled(18)))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(host.name).font(.system(size: scaled(17), weight: .medium)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(host.kind == .local ? "Shell" : host.kind.label)
                        if host.mux != .none { Text("·"); Text(host.mux.label) }
                        if host.kind != .local { Text("·"); Text(host.address).truncationMode(.middle) }
                    }
                    .font(.system(size: scaled(13), design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: scaledHeight(64))
            .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(Theme.primary)
        }
        .buttonStyle(.plain)
    }
}

/// The session itself, edge to edge on its dark ground, with a slim bar to go back or close it.
private struct TerminalScreen: View {
    let terminal: TerminalStore
    let tab: TerminalTab
    @State private var confirmingClose = false
    @State private var choosingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var pasting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    Haptics.tap()
                    terminal.active = nil
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: scaled(16), weight: .semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Sessions")
                VStack(alignment: .leading, spacing: 1) {
                    // The connection's own name. What a program sets, like herdr's "host.local: workspace", is long
                    // and says what the subtitle already does.
                    Text(tab.host.name).font(.system(size: scaled(15), weight: .semibold, design: .monospaced)).lineLimit(1)
                    Text(tab.ended ? "Ended" : tab.host.mux == .herdr ? tab.muxLine
                         : tab.host.kind == .local ? "Shell on this \(Host.name)" : tab.host.address)
                        .font(.system(size: scaled(12), design: .monospaced)).foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                KindBadge(kind: tab.host.kind)
                if !tab.ended {
                    Menu {
                        Button("Photo Library", systemImage: "photo.on.rectangle") { choosingPhoto = true }
                        if UIPasteboard.general.hasImages {
                            Button("Paste Image", systemImage: "doc.on.clipboard") {
                                if let image = UIPasteboard.general.image { send(image) }
                            }
                        }
                    } label: {
                        Group {
                            if pasting { ProgressView().tint(.white) } else { Image(systemName: "photo.badge.plus") }
                        }
                        .font(.system(size: scaled(14), weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .accessibilityLabel("Attach Image")
                    .disabled(pasting)
                }
                Button { confirmingClose = true } label: {
                    Image(systemName: "xmark").font(.system(size: scaled(14), weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .accessibilityLabel(tab.ended ? "Remove Session" : "Close Session")
                .confirmationDialog(tab.ended ? "Remove this session?"
                                    : tab.host.mux == .none ? "Close this session? It stops on the \(Host.name) too."
                                    : "Close this session? Its \(tab.host.mux.label) session keeps running, to attach to later.",
                                    isPresented: $confirmingClose, titleVisibility: .visible) {
                    Button(tab.ended ? "Remove" : "Close Session", role: .destructive) { terminal.close(tab) }
                }
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            TerminalSurface(tab: tab)
                .padding(.horizontal, 6)
            if tab.ended {
                Button {
                    let host = tab.host
                    terminal.close(tab)
                    Task { await terminal.open(host) }
                } label: {
                    Label("Connect Again", systemImage: "arrow.clockwise")
                        .font(.system(size: scaled(15), weight: .medium))
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 12)
            }
        }
        .overlay(alignment: .top) {
            if let error = terminal.errorText ?? (tab.ended ? nil : tab.outbox.problem) {
                Text(error)
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.danger.opacity(0.9), in: Capsule())
                    .padding(.top, 56)
                    .onTapGesture { terminal.errorText = nil }
            }
        }
        .background(Color(uiColor: TerminalTab.background).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { send(image) }
            }
        }
    }

    /// Onto the Mac's clipboard, then Ctrl+V in the session: Claude Code and herdr attach it as if pasted there.
    private func send(_ image: UIImage) {
        pasting = true
        Task {
            await terminal.paste(image, into: tab)
            pasting = false
            _ = tab.view.becomeFirstResponder()
        }
    }
}

/// The session's own terminal view, the same one each time, so nothing is redrawn or lost.
private struct TerminalSurface: UIViewRepresentable {
    let tab: TerminalTab

    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.backgroundColor = TerminalTab.background
        place(in: holder)
        return holder
    }

    func updateUIView(_ holder: UIView, context: Context) {
        if tab.view.superview !== holder { place(in: holder) }
    }

    private func place(in holder: UIView) {
        tab.view.removeFromSuperview()
        tab.view.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(tab.view)
        NSLayoutConstraint.activate([
            tab.view.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            tab.view.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            tab.view.topAnchor.constraint(equalTo: holder.topAnchor),
            tab.view.bottomAnchor.constraint(equalTo: holder.keyboardLayoutGuide.topAnchor),
        ])
        if !tab.ended { DispatchQueue.main.async { _ = tab.view.becomeFirstResponder() } }
    }
}

/// A new connection, or changes to a saved one. Saved on the Mac, which makes the connection.
private struct ConnectionEditor: View {
    let terminal: TerminalStore
    @State var host: TerminalHost
    @State private var port: String
    @State private var errorText: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    init(terminal: TerminalStore, host: TerminalHost) {
        self.terminal = terminal
        _host = State(initialValue: host)
        _port = State(initialValue: String(host.port))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $host.name)
                    Picker("Connect With", selection: $host.kind) {
                        ForEach(TerminalHost.Kind.allCases, id: \.self) { kind in Text(kind.label).tag(kind) }
                    }
                    .pickerStyle(.segmented)
                }
                if host.kind != .local {
                    Section {
                        TextField("Address", text: $host.host, prompt: Text("server.example.com"))
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        TextField("User", text: $host.user, prompt: Text("Optional"))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Port", text: $port).keyboardType(.numberPad)
                    } footer: {
                        Text(host.kind == .mosh
                             ? "Mosh keeps the connection through changing networks. It needs mosh on the \(Host.name) and the server: brew install mosh."
                             : "Uses the \(Host.name)'s keys in ~/.ssh. Nothing secret is kept on this device.")
                    }
                }
                Section {
                    Picker("Multiplexer", selection: $host.mux) {
                        ForEach(TerminalHost.Mux.allCases, id: \.self) { mux in Text(mux.label).tag(mux) }
                    }
                    .pickerStyle(.segmented)
                    if host.mux != .none {
                        TextField("Session", text: $host.session, prompt: Text(host.mux == .tmux ? "main" : "default"))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                } header: {
                    Text("Multiplexer")
                } footer: {
                    switch host.mux {
                    case .none: Text("A plain shell. It ends when the session closes.")
                    case .tmux: Text("Attaches to this tmux session, or starts it, so the work survives a dropped connection.")
                    case .herdr: Text("Attaches to your herdr session, with its agents, tabs and images. Leave the name empty for the default session.")
                    }
                }
                if let errorText {
                    Text(errorText).foregroundStyle(Theme.danger)
                }
                if !host.id.isEmpty {
                    Section {
                        Button("Delete Connection", role: .destructive) {
                            Task {
                                await terminal.delete(host)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle(host.id.isEmpty ? "New Connection" : "Edit Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(saving || (host.kind != .local && host.host.isEmpty))
                }
            }
        }
    }

    private func save() {
        var saved = host
        saved.port = Int(port) ?? 22
        if saved.mux == .none { saved.session = "" } else if saved.mux == .tmux, saved.session.isEmpty { saved.session = "main" }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await terminal.save(saved)
                dismiss()
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}
