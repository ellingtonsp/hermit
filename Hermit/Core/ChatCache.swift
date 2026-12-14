import Foundation

/// The last transcript of each chat, kept in Caches so a chat opens instantly and then updates.
/// iOS may clear it at any time, which only costs that instant first view.
enum ChatCache {
    struct Snapshot: Sendable {
        let rows: [TranscriptMessage]
        let calls: [CallRecord]
        let lines: [ChatLine]
    }
    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "chats")
    }

    private static func file(_ session: String) -> URL {
        folder.appending(path: session.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "chat")
    }

    static func save(_ data: Data, session: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(session), options: .atomic)
    }

    /// For rows put together on the phone, from the saved ones and the newest few.
    static func save(_ rows: [TranscriptMessage], session: String) {
        guard let data = try? JSONEncoder().encode(TranscriptPage(data: rows)) else { return }
        save(data, session: session)
    }

    /// Call records beside the transcript, so a cached chat matches the loaded one and needn't redraw.
    static func saveCalls(_ calls: [CallRecord], session: String) {
        guard let data = try? JSONEncoder().encode(calls) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(session + ".calls"), options: .atomic)
    }

    /// Off the main thread, because a long chat's transcript can be close to a megabyte.
    static func snapshot(session: String) async -> Snapshot? {
        let url = file(session)
        let callsURL = file(session + ".calls")
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url),
                  let page = try? JSONDecoder().decode(TranscriptPage.self, from: data) else { return nil }
            let calls = (try? Data(contentsOf: callsURL)).flatMap { try? JSONDecoder().decode([CallRecord].self, from: $0) } ?? []
            return Snapshot(rows: page.data, calls: calls, lines: ChatModel.mergedLines(page.data, calls: calls))
        }.value
    }
}
