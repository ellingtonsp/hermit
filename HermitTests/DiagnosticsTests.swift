import Foundation
import Testing
@testable import Hermit

/// A problem report keeps the shape of a failed request and nothing the owner wrote or named.
@Suite struct DiagnosticsTests {
    @Test func pathsKeepTheirShapeButLoseNamesAndIDs() {
        #expect(Diagnostics.shape(of: "/app/hermes/family/api/sessions/20260101_090000_a1b2c3/messages")
                == "/app/hermes/:bot/api/sessions/:id/messages")
        #expect(Diagnostics.shape(of: "/p/sales-team/v1/runs") == "/p/:bot/v1/runs")
        #expect(Diagnostics.shape(of: "/app/avatars/sales-lead.png") == "/app/avatars/:bot")
        #expect(Diagnostics.shape(of: "/app/status") == "/app/status")
        #expect(Diagnostics.shape(of: "/app/terminal/stream") == "/app/terminal/stream")
    }

    @Test func theFileReadsPlainly() {
        let text = String(decoding: Diagnostics.json(["path": "/app/status"]), as: UTF8.self)
        #expect(text.contains("\"/app/status\""))
    }
}
