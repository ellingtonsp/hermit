import Foundation
import Testing
@testable import Hermit

@MainActor
struct MessageSearchTests {
    @Test func emptyResultsOnlyAfterSuccessfulSearch() async {
        let search = MessageSearch()
        #expect(!search.showsNoResults(chatCount: 0))
        await search.run("  plans \n", delay: .zero) { query in
            #expect(query == "plans")
            return []
        }
        #expect(search.query == "plans")
        #expect(search.showsNoResults(chatCount: 0))
        #expect(!search.showsNoResults(chatCount: 1))
    }

    @Test func failureIsNotAnEmptyResultAndCanRetry() async {
        let search = MessageSearch()
        await search.run("plans", delay: .zero) { _ in throw URLError(.notConnectedToInternet) }
        guard case .failed = search.phase else { Issue.record("Expected a search error"); return }
        #expect(!search.showsNoResults(chatCount: 0))
        await search.run("plans", delay: .zero) { _ in [] }
        #expect(search.phase == .loaded)
    }

    @Test func shortQueryClearsResultsWithoutFetching() async {
        let search = MessageSearch()
        await search.run("plans", delay: .zero) { _ in [Self.hit] }
        #expect(search.hits.count == 1)
        #expect(!search.showsNoResults(chatCount: 0))
        await search.run(" p ", delay: .zero) { _ in Issue.record("Short query fetched"); return [] }
        #expect(search.hits.isEmpty)
        #expect(search.phase == .idle)
    }

    @Test func olderResponseCannotOverwriteNewQuery() async {
        let search = MessageSearch()
        let gate = SearchGate()
        let old = Task { await search.run("old", delay: .zero) { _ in await gate.wait() } }
        await gate.waitUntilRequested()
        #expect(search.phase == .searching)
        #expect(!search.showsNoResults(chatCount: 0))
        await search.run("new", delay: .zero) { _ in [] }
        await gate.finish([Self.hit])
        await old.value
        #expect(search.query == "new")
        #expect(search.hits.isEmpty)
        #expect(search.phase == .loaded)
    }

    @Test func cancelledRequestCannotPublishEvenIfTransportIgnoresCancellation() async {
        let search = MessageSearch()
        let gate = SearchGate()
        let task = Task { await search.run("plans", delay: .zero) { _ in await gate.wait() } }
        await gate.waitUntilRequested()
        task.cancel()
        await gate.finish([Self.hit])
        await task.value
        #expect(search.hits.isEmpty)
        #expect(search.phase == .idle)
        #expect(!search.showsNoResults(chatCount: 0))
    }

    nonisolated private static let hit = SearchHit(profile: "demo", session: "s1", id: "1", role: "user", at: 1, snippet: "plans")
}

private actor SearchGate {
    private var response: CheckedContinuation<[SearchHit], Never>?
    private var started: CheckedContinuation<Void, Never>?
    func wait() async -> [SearchHit] {
        await withCheckedContinuation { continuation in
            response = continuation
            started?.resume()
            started = nil
        }
    }
    func waitUntilRequested() async {
        if response != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func finish(_ hits: [SearchHit]) { response?.resume(returning: hits); response = nil }
}
