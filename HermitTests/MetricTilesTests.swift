import SwiftUI
import Testing
@testable import Hermit

/// A row of number tiles, measured in a window as a card shows it, since labels are measured once on screen.
@MainActor
struct MetricTilesTests {
    private static let long = "Average days to close a deal"

    private func height(_ items: [(label: String, delta: String?)]) async throws -> CGFloat {
        let json = items.map { item in
            #"{"label": "\#(item.label)", "value": "12""# + (item.delta.map { #", "delta": "\#($0)", "trend": "up""# } ?? "") + "}"
        }.joined(separator: ", ")
        let card = try #require(RichCard.parse(toolResult: #"{"card": {"app": "X", "title": "T", "blocks": [{"type": "metrics", "items": [\#(json)]}]}}"#))
        var measured: CGFloat = 0
        // Far more room than it needs, so a row that stretches shows up too.
        let host = UIHostingController(rootView: MetricTiles(items: card.blocks?.first?.items ?? [])
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured = $0 }
            .frame(width: 340, height: 700))
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow()
        window.frame = CGRect(x: 0, y: 0, width: 340, height: 700)
        window.rootViewController = host
        window.isHidden = false
        for _ in 0..<5 {
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(40))
        }
        window.isHidden = true
        return measured
    }

    @Test(arguments: [2, 3, 4]) func aChangeLineTakesRoomOnlyWhenATileHasOne(count: Int) async throws {
        let plain = Array(repeating: (label: "Open", delta: String?.none), count: count)
        var one = plain
        one[1].delta = "+3"
        let none = try await height(plain), some = try await height(one)
        let all = try await height(plain.map { ($0.label, "+3") })
        #expect(none > 0 && none < 200)
        #expect(some > none)
        #expect(some == all)
    }

    /// The change sits under the short label. The row is as tall as if both were in one tile only when the short
    /// label's value has moved down level with the long one's.
    @Test func valuesShareALineWhenALabelWraps() async throws {
        let apart = try await height([(Self.long, nil), ("Won", "+3"), ("Lost", nil)])
        let together = try await height([(Self.long, "+3"), ("Won", nil), ("Lost", nil)])
        let short = try await height([("Open", "+3"), ("Won", nil), ("Lost", nil)])
        #expect(together > short)
        #expect(apart == together)
    }
}
