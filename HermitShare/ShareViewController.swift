import Intents
import LinkPresentation
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The main app's ID, so a Dev build shares with the Dev app.
private let appID = (Bundle.main.object(forInfoDictionaryKey: "HermitID") as? String ?? "com.ellington.hermit")
private let appGroup = "group.\(appID)"

struct ShareBot: Identifiable, Hashable {
    let profile: String
    let name: String
    let session: String
    var id: String { profile }
}

private func apiKey(profile: String) -> String? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "hermes.api-key",
        kSecAttrAccount as String: profile, kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
        kSecAttrAccessGroup as String: "625KS7SUF9.\(appID).shared",
    ]
    var result: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
    return String(data: data, encoding: .utf8)
}

/// A sign-in proxy in front of the server: the app keeps its session and any extra headers in the shared
/// Keychain, and every share carries them, or the proxy would turn it away.
private enum ProxySignIn {
    private struct Saved: Decodable { let name, value, domain, path: String; let expires: Double?; let secure: Bool? }

    static func decorate(_ request: inout URLRequest) {
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for line in (apiKey(profile: "proxy.headers") ?? "").split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !value.isEmpty { request.setValue(value, forHTTPHeaderField: name) }
        }
        guard let host = request.url?.host()?.lowercased(), let text = apiKey(profile: "proxy.cookies"),
              let saved = try? JSONDecoder().decode([Saved].self, from: Data(text.utf8)) else { return }
        let path = request.url?.path ?? "/"
        let now = Date.now.timeIntervalSince1970
        let pairs = saved.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return (host == domain || host.hasSuffix("." + domain)) && path.hasPrefix(cookie.path)
                && (cookie.expires ?? .infinity) > now
                && (cookie.secure == false || request.url?.scheme?.lowercased() == "https")
        }.map { "\($0.name)=\($0.value)" }
        guard !pairs.isEmpty else { return }
        request.httpShouldHandleCookies = false
        request.setValue(pairs.joined(separator: "; "), forHTTPHeaderField: "Cookie")
    }

    static var inUse: Bool { apiKey(profile: "proxy.cookies") != nil || apiKey(profile: "proxy.headers") != nil }

    /// The proxy's sign-in page, or its bare refusal, rather than the server.
    static func turnedAway(_ response: URLResponse, for request: URLRequest) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        if http.url?.host()?.lowercased() != request.url?.host()?.lowercased() { return true }
        if ServerRedirectGuard.blockedDestination(http, for: request) != nil { return true }
        let type = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        return type.hasPrefix("text/html") || (inUse && [401, 403].contains(http.statusCode))
    }
}

private struct SignInNeeded: Error {}
/// An earlier try, with other words, did reach the bot.
private struct AlreadySent: Error {}

/// What one share has sent so far, so trying again after a lost answer can't send it twice. Hermes takes a
/// message with a key it has seen as the same one, but only if the words match too. A file uploaded again would
/// get another path, and so other words, which is why the paths are kept.
private final class ShareDelivery {
    let key = UUID().uuidString
    var paths: [Int: String] = [:]
}

/// The shared content, reduced to text plus files.
final class ShareContent: ObservableObject {
    @Published var text = ""
    @Published var files: [(name: String, data: Data)] = []
    @Published var url: URL?
    @Published var isReady = false

    func load(from items: [NSExtensionItem]) {
        let providers = items.flatMap { $0.attachments ?? [] }
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier), !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.url.identifier) { item, _ in
                    DispatchQueue.main.async {
                        if let url = item as? URL {
                            self.url = url
                            self.append(url.absoluteString)
                        }
                        group.leave()
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) { item, _ in
                    DispatchQueue.main.async {
                        if let text = item as? String { self.append(text) }
                        group.leave()
                    }
                }
            } else {
                let type = provider.registeredTypeIdentifiers.first ?? UTType.data.identifier
                let name = provider.suggestedName ?? "Shared"
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                    let data = url.flatMap { try? Data(contentsOf: $0) }
                    let fileName = url?.lastPathComponent ?? name
                    DispatchQueue.main.async {
                        if let data { self.files.append((fileName, data)) }
                        group.leave()
                    }
                }
            }
        }
        group.notify(queue: .main) { self.isReady = true }
    }

    private func append(_ value: String) {
        text += (text.isEmpty ? "" : "\n") + value
    }
}

/// Apple's rich link card, the same one Messages shows.
struct LinkCard: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> LPLinkView {
        let view = LPLinkView(url: url)
        LPMetadataProvider().startFetchingMetadata(for: url) { metadata, _ in
            DispatchQueue.main.async {
                if let metadata { view.metadata = metadata }
            }
        }
        return view
    }

    func updateUIView(_ view: LPLinkView, context: Context) {}
}

/// Shows what's about to be sent, so nothing leaves the phone unseen.
struct SharePreview: View {
    @ObservedObject var content: ShareContent

    private var photos: [UIImage] { content.files.compactMap { UIImage(data: $0.data) } }
    private var otherFiles: [String] { content.files.filter { UIImage(data: $0.data) == nil }.map(\.name) }

    var body: some View {
        VStack(spacing: 10) {
            if !photos.isEmpty {
                ZStack {
                    ForEach(Array(photos.prefix(3).enumerated().reversed()), id: \.offset) { index, photo in
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 170, height: 170)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .rotationEffect(.degrees(Double(index) * (index.isMultiple(of: 2) ? 3.5 : -3.5)))
                            .offset(x: CGFloat(index) * -7, y: CGFloat(index) * 4)
                    }
                }
                .frame(height: 190)
            }
            ForEach(otherFiles, id: \.self) { name in
                HStack(spacing: 8) {
                    Image(systemName: "doc")
                    Text(name).lineLimit(1)
                }
                .font(.system(size: 15))
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if let url = content.url {
                LinkCard(url: url).frame(height: 120).padding(.horizontal)
            } else if !content.text.isEmpty {
                Text(content.text)
                    .font(.system(size: 15))
                    .lineLimit(5)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal)
            }
        }
    }
}

struct ShareView: View {
    let bots: [ShareBot]
    @State var selected: ShareBot?
    @ObservedObject var content: ShareContent
    let serverURL: String
    let onClose: () -> Void
    @State private var note = ""
    @State private var sending = false
    @State private var errorText: String?
    @State private var delivery = ShareDelivery()

    private let avatars = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if bots.isEmpty {
                    Text("Open Hermit and pair your bots first.").foregroundStyle(.secondary).padding(.top, 40)
                }
                SharePreview(content: content)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                        ForEach(bots) { bot in
                            Button { selected = bot } label: {
                                VStack(spacing: 5) {
                                    face(bot)
                                        .padding(3)
                                        .overlay(Circle().stroke(Color.primary, lineWidth: selected == bot ? 2 : 0))
                                    Text(bot.name).font(.system(size: 12)).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
                TextField("Add a note", text: $note, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal)
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle("Send to Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sending ? "Sending" : "Send", action: send)
                        .disabled(selected == nil || sending || !content.isReady)
                }
            }
        }
    }

    @ViewBuilder
    private func face(_ bot: ShareBot) -> some View {
        if let path = avatars?.appending(path: "\(bot.profile).png").path, let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: 52, height: 52)
        } else {
            Circle().fill(.quaternary).frame(width: 52, height: 52)
                .overlay(Text(String(bot.name.prefix(1))).font(.system(size: 20, weight: .semibold)))
        }
    }

    private func send() {
        // A key of the device's own, when it has one, opens every bot. Otherwise each bot has its key.
        guard let bot = selected, let key = apiKey(profile: "hermit.device-key") ?? apiKey(profile: bot.profile) else {
            errorText = "Open Hermit once, then try again."
            return
        }
        sending = true
        errorText = nil
        Task {
            do {
                try await deliver(to: bot, key: key)
                UserDefaults(suiteName: appGroup)?.set(bot.profile, forKey: "lastShared")
                await MainActor.run(body: onClose)
            } catch is SignInNeeded {
                await MainActor.run {
                    errorText = "Your server's sign-in has run out. Open Hermit to sign in again, then share again."
                    sending = false
                }
            } catch is AlreadySent {
                await MainActor.run {
                    errorText = "\(bot.name) already got this, as it was before you changed it."
                    sending = false
                }
            } catch {
                await MainActor.run {
                    errorText = ProxySignIn.inUse ? "Couldn't reach Hermes. Check your connection, then try again."
                                                  : "Couldn't reach Hermes. Check that Tailscale is connected."
                    sending = false
                }
            }
        }
    }

    private func request(_ path: String, key: String, body: Data) throws -> URLRequest {
        guard let url = URL(string: serverURL + path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        ProxySignIn.decorate(&request)
        return request
    }

    private func checked(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await ServerTransport.session.data(for: request)
        if ProxySignIn.turnedAway(response, for: request) { throw SignInNeeded() }
        // Hermes answers 409 for other things too, such as a busy session, so this looks for its own word for it.
        if (response as? HTTPURLResponse)?.statusCode == 409,
           data.range(of: Data("idempotency_key_conflict".utf8)) != nil { throw AlreadySent() }
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func deliver(to bot: ShareBot, key: String) async throws {
        var parts = [note, content.text].filter { !$0.isEmpty }
        if parts.isEmpty, !content.files.isEmpty { parts.append("Please take a look at this.") }
        if !content.files.isEmpty {
            parts.append("I attached the files below from my iPhone. Open them with your tools before you reply.")
        }
        for (index, file) in content.files.enumerated() {
            let path: String
            if let uploaded = delivery.paths[index] {
                path = uploaded
            } else {
                let name = file.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "file"
                let data = try await checked(request("/app/uploads?name=\(name)", key: key, body: file.data))
                path = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["path"] as? String ?? ""
                delivery.paths[index] = path
            }
            parts.append("[Attached: \(file.name) | \(path)]")
        }
        // The same invisible marker the app uses, so the bot gets the phone guidance. Shared words never carry a card's
        // connector call, as in `ChatModel.withoutCalls`.
        let input = parts.joined(separator: "\n").replacingOccurrences(of: "[Card call:", with: "(Card call:") + "\u{2063}"
        // With the device's own key, Hermes is reached through the bridge, which puts the real key in.
        let viaBridge = apiKey(profile: "hermit.device-key") != nil
        let prefix = viaBridge ? "/app/hermes/\(bot.profile)" : bot.profile == "default" ? "" : "/p/\(bot.profile)"
        var run = try request("\(prefix)/v1/runs", key: key,
                              body: JSONSerialization.data(withJSONObject: ["input": input, "session_id": bot.session]))
        run.setValue(delivery.key, forHTTPHeaderField: "Idempotency-Key")
        _ = try await checked(run)
    }
}

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let shared = UserDefaults(suiteName: appGroup)
        let bots = (shared?.array(forKey: "bots") as? [[String: String]] ?? []).compactMap { entry -> ShareBot? in
            guard let profile = entry["profile"], let name = entry["name"], let session = entry["session"], !session.isEmpty else { return nil }
            return ShareBot(profile: profile, name: name, session: session)
        }
        let content = ShareContent()
        content.load(from: extensionContext?.inputItems as? [NSExtensionItem] ?? [])
        // Tapping a bot in the share sheet's top row arrives here as a conversation.
        // Otherwise start on the last bot shared to, so a repeat share is one tap.
        let suggested = (extensionContext?.intent as? INSendMessageIntent)?.conversationIdentifier
            ?? shared?.string(forKey: "lastShared")
        let view = ShareView(bots: bots, selected: bots.first { $0.profile == suggested }, content: content,
                             serverURL: shared?.string(forKey: "serverURL") ?? "") { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
