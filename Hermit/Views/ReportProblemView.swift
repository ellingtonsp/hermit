import MessageUI
import PhotosUI
import SwiftUI

/// Settings → Report a Problem: what happened in the sender's words, and, if they agree, diagnostics they can
/// read first. It goes by email, so it reaches us from anyone's copy of the app and we can write back.
struct ReportProblemView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var includeDiagnostics = true
    @State private var summary: [String: Any]?
    @State private var showIncluded = false
    @State private var picked: PhotosPickerItem?
    @State private var screenshot: Data?
    @State private var composing = false
    @State private var sharing: [Any]?
    @State private var outcome: String?

    private var isTestFlight: Bool { Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" }
    private var crashCount: Int { (summary?["crashReports"] as? Int) ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Report a Problem").font(.system(size: scaled(19)))
                }
                Text("What happened, and what did you expect?")
                    .font(.system(size: scaled(15), weight: .medium))
                SettingsCard {
                    TextField("It froze when I…", text: $text, axis: .vertical)
                        .lineLimit(5...12)
                        .font(.system(size: scaled(16)))
                        .padding(14)
                }
                SettingsCard {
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
                    PhotosPicker(selection: $picked, matching: .screenshots) {
                        SettingsRow(title: screenshot == nil ? "Add a Screenshot" : "Screenshot added",
                                    subtitle: screenshot == nil ? "If it shows the problem" : "Tap to choose another", showsChevron: false)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: send) {
                    Text("Send Report")
                        .font(.system(size: scaled(17), weight: .semibold))
                        .foregroundStyle(Theme.pillText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Theme.pill, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (includeDiagnostics && summary == nil))
                .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                if let outcome {
                    Text(outcome).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                Text("It opens in Mail, addressed to \(Diagnostics.supportEmail), so you can read it before it goes and we can write back.\(isTestFlight ? " In TestFlight you can also take a screenshot and tap Share Beta Feedback." : "")")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { summary = await Diagnostics.summary(store: store) }
        .onChange(of: picked) { _, item in
            Task { screenshot = try? await item?.loadTransferable(type: Data.self) }
        }
        .sheet(isPresented: $showIncluded) {
            IncludedView(json: String(decoding: Diagnostics.json(summary ?? [:]), as: UTF8.self), crashes: crashCount)
        }
        .sheet(isPresented: $composing) {
            MailComposer(subject: subject, body: mailBody, attachments: attachments) { result in
                composing = false
                if result == .sent { outcome = "Sent. Thank you."; text = ""; screenshot = nil; picked = nil }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
            if let sharing { ShareSheet(items: sharing).ignoresSafeArea() }
        }
    }

    private var subject: String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "A problem"
        return "Hermit: " + String(first.prefix(70))
    }

    private var mailBody: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
        return text + "\n\n—\nHermit \(version) on \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
            + (includeDiagnostics ? "\nDiagnostics attached." : "")
    }

    private var attachments: [MailComposer.Attachment] {
        var files: [MailComposer.Attachment] = []
        if includeDiagnostics, let summary {
            files.append(.init(data: Diagnostics.json(summary), type: "application/json", name: "hermit-diagnostics.json"))
            for file in Diagnostics.crashFiles {
                if let data = try? Data(contentsOf: file) { files.append(.init(data: data, type: "application/json", name: file.lastPathComponent)) }
            }
        }
        if let screenshot { files.append(.init(data: screenshot, type: "image/png", name: "screenshot.png")) }
        return files
    }

    private func send() {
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
