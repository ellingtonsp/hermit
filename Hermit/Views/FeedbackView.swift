import MessageUI
import PhotosUI
import SwiftUI

/// Settings → Send Feedback: a problem, an idea or a question in the sender's words. A problem can carry
/// diagnostics, which they can read first. It's sent from here, or by email when that doesn't work.
struct FeedbackView: View {
    /// Opened by the offer after a crash.
    var afterCrash = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = Feedback.Kind.problem
    @State private var text = ""
    @AppStorage("feedback.reply") private var reply = ""
    @State private var includeDiagnostics = true
    @State private var summary: [String: Any]?
    @State private var showIncluded = false
    @State private var picked: PhotosPickerItem?
    @State private var screenshot: Data?
    @State private var composing = false
    @State private var sharing: [Any]?
    @State private var outcome: String?
    @State private var sending = false
    @State private var failed = false
    @State private var sent = false
    @State private var id = UUID()

    private var kind: Feedback.Kind { afterCrash ? .crash : chosen }
    private var takesDiagnostics: Bool { kind == .problem || kind == .crash }
    private var sendsDiagnostics: Bool { takesDiagnostics && includeDiagnostics }
    private var crashCount: Int { (summary?["crashReports"] as? Int) ?? 0 }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var address: String { reply.trimmingCharacters(in: .whitespaces) }
    private var canSend: Bool {
        !sending && (kind == .crash ? sendsDiagnostics || !trimmed.isEmpty : !trimmed.isEmpty) && Feedback.canReply(to: address)
            && summary != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text(afterCrash ? "Send Crash Report" : "Send Feedback").font(.system(size: scaled(19)))
                }
                if sent { thanks } else { form }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.immediately)
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { summary = await Diagnostics.summary(store: store) }
        .onChange(of: picked) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self) else { return }
                screenshot = await PendingAttachment.prepare(data)?.data
            }
        }
        .sheet(isPresented: $showIncluded) {
            IncludedView(json: String(decoding: Diagnostics.json(summary ?? [:]), as: UTF8.self), crashes: crashCount)
        }
        .sheet(isPresented: $composing) {
            MailComposer(subject: subject, body: mailBody, attachments: attachments) { result in
                composing = false
                if result == .sent { withAnimation(.snappy) { sent = true } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
            if let sharing { ShareSheet(items: sharing).ignoresSafeArea() }
        }
    }

    private var thanks: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green).accessibilityHidden(true)
            Text("Sent. Thank you.").font(.system(size: scaled(19), weight: .semibold))
            if !address.isEmpty {
                Text("We'll write to \(address) if there's something to ask or tell you.")
                    .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            }
            Button("Done") { dismiss() }.font(.system(size: scaled(17), weight: .medium)).padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    @ViewBuilder
    private var form: some View {
        if !afterCrash {
            Picker("Kind", selection: $chosen) {
                ForEach(Feedback.Kind.choices, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        Text(kind.prompt).font(.system(size: scaled(15), weight: .medium))
        SettingsCard {
            TextField(kind.example, text: $text, axis: .vertical)
                .lineLimit(5...12)
                .font(.system(size: scaled(16)))
                .padding(14)
        }
        SettingsCard {
            TextField("Your email, if you'd like a reply", text: $reply)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: scaled(16)))
                .padding(14)
            if !Feedback.canReply(to: address) {
                Text("That doesn't look like an email address.")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.danger)
                    .padding(.horizontal, 14).padding(.bottom, 12)
            }
        }
        SettingsCard {
            if takesDiagnostics {
                Toggle(isOn: $includeDiagnostics) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Include diagnostics").font(.system(size: scaled(16)))
                        Text(crashCount > 0 ? "Versions, recent errors and \(crashCount) crash report\(crashCount == 1 ? "" : "s")"
                                            : "Versions, settings and recent errors")
                            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(14)
                if includeDiagnostics {
                    CardDivider()
                    Button { showIncluded = true } label: {
                        SettingsRow(title: "See what's included", subtitle: "No keys, addresses or chats")
                    }
                    .buttonStyle(.plain)
                    .disabled(summary == nil)
                }
                CardDivider()
            }
            PhotosPicker(selection: $picked, matching: .screenshots) {
                SettingsRow(title: screenshot == nil ? "Add a Screenshot" : "Screenshot added",
                            subtitle: screenshot == nil ? "Check it shows nothing private" : "Tap to choose another", showsChevron: false)
            }
            .buttonStyle(.plain)
        }
        Button { Task { await send() } } label: {
            Group {
                if sending { ProgressView().tint(Theme.pillText) } else { Text("Send") }
            }
            .font(.system(size: scaled(17), weight: .semibold))
            .foregroundStyle(Theme.pillText)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Theme.pill, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .opacity(canSend || sending ? 1 : 0.5)
        if let outcome {
            Text(outcome).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
        }
        if failed {
            Button("Email It Instead", action: email).font(.system(size: scaled(16), weight: .medium))
        }
        Text("This goes to the people who make Hermit and is kept in a private list, with your Hermit version and \(Device.name) model. It doesn't pass through your bots or your \(Host.name).")
            .font(.system(size: scaled(13)))
            .foregroundStyle(Theme.secondary)
    }

    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }
    private var version: String { info["CFBundleShortVersionString"] as? String ?? "?" }
    private var build: String { info["CFBundleVersion"] as? String ?? "?" }

    private var facts: [String: String] {
        let app = summary?["app"] as? [String: Any], device = summary?["device"] as? [String: Any]
        return ["version": version, "build": build, "device": device?["model"] as? String ?? Device.name,
                "system": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", "source": app?["from"] as? String ?? ""]
    }

    private func send() async {
        sending = true
        outcome = nil
        defer { sending = false }
        let report = Feedback(id: id, kind: kind, text: trimmed, reply: address, facts: facts,
                              files: attachments.map { .init(name: $0.name, data: $0.data) })
        do {
            try await report.send()
            Haptics.success()
            withAnimation(.snappy) { sent = true }
        } catch {
            outcome = error.localizedDescription
            failed = true
        }
    }

    private var subject: String {
        let first = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? kind.title
        return "Hermit: " + String(first.prefix(70))
    }

    private var mailBody: String {
        text + "\n\n—\nHermit \(version) (\(build)) on \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
            + (sendsDiagnostics ? "\nDiagnostics attached." : "")
    }

    /// The screenshot ahead of the crash reports, which are the ones left out when it's all too much to send.
    private var attachments: [MailComposer.Attachment] {
        var files: [MailComposer.Attachment] = []
        if sendsDiagnostics, let summary {
            files.append(.init(data: Diagnostics.json(summary), type: "application/json", name: "hermit-diagnostics.json"))
        }
        if let screenshot { files.append(.init(data: screenshot, type: "image/jpeg", name: "screenshot.jpg")) }
        if sendsDiagnostics {
            for file in Diagnostics.crashFiles {
                if let data = try? Data(contentsOf: file) { files.append(.init(data: data, type: "application/json", name: file.lastPathComponent)) }
            }
        }
        return files
    }

    private func email() {
        if MFMailComposeViewController.canSendMail() {
            composing = true
            return
        }
        // No Mail account here: hand the same report to whatever the person uses, addressed in the text.
        let folder = FileManager.default.temporaryDirectory.appending(path: "hermit-report", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var items: [Any] = ["To: \(Diagnostics.supportEmail)\nSubject: \(subject)\n\n\(mailBody)"]
        for file in attachments {
            let url = folder.appending(path: file.name)
            if (try? file.data.write(to: url)) != nil { items.append(url) }
        }
        sharing = items
    }
}

/// The diagnostics exactly as they'd be sent.
private struct IncludedView: View {
    let json: String
    let crashes: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("This is the diagnostics file, as it would be sent.\(crashes > 0 ? " \(crashes) crash report\(crashes == 1 ? " from Apple goes" : "s from Apple go") with it." : "")")
                        .font(.system(size: scaled(14)))
                        .foregroundStyle(Theme.secondary)
                    Text(json)
                        .font(.system(size: scaled(12), design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Theme.codeFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(16)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .navigationTitle("What's Included")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct MailComposer: UIViewControllerRepresentable {
    struct Attachment { let data: Data; let type: String; let name: String }
    let subject: String
    let body: String
    let attachments: [Attachment]
    let finished: (MFMailComposeResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([Diagnostics.supportEmail])
        mail.setSubject(subject)
        mail.setMessageBody(body, isHTML: false)
        for file in attachments { mail.addAttachmentData(file.data, mimeType: file.type, fileName: file.name) }
        return mail
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let finished: (MFMailComposeResult) -> Void
        init(finished: @escaping (MFMailComposeResult) -> Void) { self.finished = finished }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            finished(result)
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
