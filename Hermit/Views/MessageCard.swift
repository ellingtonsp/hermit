import MessageUI
import SwiftUI

/// A text message draft. You can edit it here, then Send opens Apple's compose sheet with it filled in,
/// and you send it from there. Hermit never sends a text by itself.
struct MessageCardBody: View {
    let message: RichCard.Message
    let answered: Bool
    let onSent: (RichCard.Message) -> Void
    @State private var recipients: String?
    @State private var text: String?
    @State private var composing = false
    @State private var errorText: String?
    @State private var cheers = 0

    private var current: RichCard.Message {
        let to = (recipients ?? message.to.joined(separator: ", "))
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return .init(to: to, body: text ?? message.body)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("To").foregroundStyle(Theme.tertiary).frame(width: 58, alignment: .leading)
                if answered {
                    Text(current.to.joined(separator: ", ")).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("", text: Binding(get: { recipients ?? message.to.joined(separator: ", ") }, set: { recipients = $0 }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                }
            }
            .font(.system(size: scaled(16)))
            .padding(.vertical, 10)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Group {
                if answered {
                    Text(current.body).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("", text: Binding(get: { text ?? message.body }, set: { text = $0 }), axis: .vertical)
                }
            }
            .font(.system(size: scaled(17)))
            .padding(.top, 12)
            if let errorText {
                Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).padding(.top, 10)
            }
            HStack {
                Spacer()
                if answered {
                    Label("Sent", systemImage: "checkmark").font(.system(size: scaled(16), weight: .medium)).foregroundStyle(Theme.secondary)
                        .celebrate(cheers)
                } else {
                    Button { compose() } label: {
                        Text("Send")
                            .font(.system(size: scaled(16), weight: .semibold))
                            .foregroundStyle(Theme.pillText)
                            .padding(.horizontal, 22)
                            .frame(height: scaledHeight(38))
                            .background(Theme.pill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 12)
        }
        .sheet(isPresented: $composing) {
            MessageComposer(message: current) { sent in
                composing = false
                if sent {
                    cheers += 1
                    onSent(current)
                }
            }
            .ignoresSafeArea()
        }
    }

    private func compose() {
        guard MFMessageComposeViewController.canSendText() else {
            errorText = "This \(Device.name) can't send text messages."
            return
        }
        guard !current.to.isEmpty else {
            errorText = "Add someone to send to."
            return
        }
        errorText = nil
        Haptics.tap()
        composing = true
    }
}

/// Apple's own compose sheet. Only the user can send from it.
struct MessageComposer: UIViewControllerRepresentable {
    let message: RichCard.Message
    let done: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = message.to
        controller.body = message.body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            done(result == .sent)
        }
    }
}

/// A conversation as Messages shows it, with your texts on the right. Reply opens the compose sheet.
struct ThreadCardBody: View {
    let thread: RichCard.Thread
    @State private var composing = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(thread.with).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)
            ForEach(Array(thread.messages.enumerated()), id: \.offset) { _, line in
                HStack {
                    if line.fromMe { Spacer(minLength: 40) }
                    VStack(alignment: line.fromMe ? .trailing : .leading, spacing: 2) {
                        Text(line.text)
                            .font(.system(size: scaled(16)))
                            .foregroundStyle(line.fromMe ? .white : Theme.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(line.fromMe ? Color(red: 0.04, green: 0.52, blue: 1) : Theme.fill,
                                        in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        if let time = AppleItems.date(line.time)?.date {
                            Text(time.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: scaled(11))).foregroundStyle(Theme.tertiary)
                        }
                    }
                    if !line.fromMe { Spacer(minLength: 40) }
                }
            }
            if let errorText {
                Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
            }
            if let handles = thread.handles, !handles.isEmpty, Integrations.isOn(Integrations.messagesCompose) {
                HStack {
                    Spacer()
                    Button { reply() } label: {
                        Text("Reply")
                            .font(.system(size: scaled(16), weight: .semibold))
                            .foregroundStyle(Theme.pillText)
                            .padding(.horizontal, 22)
                            .frame(height: scaledHeight(38))
                            .background(Theme.pill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)
            }
        }
        .sheet(isPresented: $composing) {
            MessageComposer(message: .init(to: thread.handles ?? [], body: "")) { _ in composing = false }
                .ignoresSafeArea()
        }
    }

    private func reply() {
        guard MFMessageComposeViewController.canSendText() else {
            errorText = "This \(Device.name) can't send text messages."
            return
        }
        Haptics.tap()
        composing = true
    }
}
