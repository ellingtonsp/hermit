import SwiftUI
import WebKit

/// The proxy's own sign-in page, for a server behind Authelia, Authentik, oauth2-proxy, Pomerium and the like.
/// Once it lets Hermit through, its session is kept and every request carries it.
struct ProxySignInView: View {
    let server: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var checking = false
    @State private var note: String?
    /// Whether the address sends Hermit to a sign-in at all, asked before the page opens. Without it, an
    /// address with no proxy in front loads, passes the check, and looks like a sign-in that worked.
    @State private var asks: Bool?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
if asks != false {
                Text("\(server.host() ?? "Your server") asks you to sign in. Hermit keeps that sign-in on this \(Device.name), the way a browser would.")
                    .font(.system(size: scaled(14)))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let note {
                    Text(note).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 18).padding(.bottom, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                switch asks {
                case nil:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case false?:
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.shield").font(.system(size: scaled(30))).foregroundStyle(Theme.secondary)
                        Text("Hermit already gets through to \(server.host() ?? "this address") without a sign-in, so there's nothing to sign in to. If you expected a sign-in page, check the address, including its port: it should be the one your sign-in proxy guards.")
                            .font(.system(size: scaled(15)))
                            .foregroundStyle(Theme.secondary)
                            .multilineTextAlignment(.center)
                        Text(server.absoluteString).font(.system(size: scaled(13), design: .monospaced)).foregroundStyle(Theme.tertiary)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case true?:
                    SignInPage(url: server, loaded: { store in await finished(store) },
                               failed: { error in note = "Couldn't open \(server.host() ?? "the server"): \(error.localizedDescription)" })
                }
            }
            .task { if asks == nil { asks = await ProxyAuth.shared.signInAnswer(server) ?? true } }
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        ProxyAuth.shared.pending = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .principal) { if checking { ProgressView() } }
            }
        }
    }

    /// Each page that finishes loading might be the end of the sign-in, so Hermit tries the server again.
    private func finished(_ cookies: WKHTTPCookieStore) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        guard await ProxyAuth.shared.adopt(from: cookies, server: server) else { return }
        note = nil
        Haptics.success()
        dismiss()
        await store.refreshAfterSignIn()
    }
}

private struct SignInPage: UIViewRepresentable {
    let url: URL
    let loaded: (WKHTTPCookieStore) async -> Void
    let failed: (Error) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(loaded: loaded, failed: failed) }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.navigationDelegate = context.coordinator
        var request = URLRequest(url: url)
        for (name, value) in ProxyAuth.extraHeaders { request.setValue(value, forHTTPHeaderField: name) }
        view.load(request)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let loaded: (WKHTTPCookieStore) async -> Void
        let failed: (Error) -> Void
        init(loaded: @escaping (WKHTTPCookieStore) async -> Void, failed: @escaping (Error) -> Void) {
            self.loaded = loaded
            self.failed = failed
        }

        /// A wrong address, or https where the server only speaks http, would otherwise leave a blank page.
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            failed(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            failed(error)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let store = webView.configuration.websiteDataStore.httpCookieStore
            Task { @MainActor in await loaded(store) }
        }
    }
}
