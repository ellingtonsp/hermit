import SwiftUI
import XCTest
@testable import Hermit

@MainActor
final class TemporaryScreenshots: XCTestCase {
    private func shoot(_ view: some View, _ name: String, then: (() -> Void)? = nil) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(4))
        snap(window, name)
        if let then {
            then()
            try await Task.sleep(for: .milliseconds(300))
            snap(window, name + "-moment")
            try await Task.sleep(for: .seconds(2))
            snap(window, name + "-after")
        }
        window.isHidden = true
    }

    private func snap(_ window: UIWindow, _ name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let shot = XCTAttachment(data: image.pngData()!, uniformTypeIdentifier: "public.png")
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testScreens() async throws {
        let store = AppStore()
        store.enterDemo()
        try await shoot(HomeView().environment(store), "home")
        try await shoot(WaitingView { _, _ in }.environment(store), "waiting") {
            for entry in store.entries() {
                guard case .bot(let bot) = entry.item else { continue }
                for card in entry.needs.compactMap(\.card) { withAnimation(.snappy) { store.chat(for: bot).close(card: card, dismissed: true) } }
            }
        }
        if let bot = store.bots.first {
            try await shoot(NavigationStack { ChatView(chat: store.chat(for: bot)) }.environment(store), "chat")
        }
        try await shoot(WhatsNewView(releases: Array(WhatsNew.releases.suffix(1))), "whatsnew")
        store.disconnect()
    }
}
