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

    /// Chats kept. Home fills in the top eight, and a long one is close to a megabyte.
    static let most = 50

    static func save(_ data: Data, session: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = file(session)
        let isNew = !FileManager.default.fileExists(atPath: url.path)
        try? data.write(to: url, options: .atomic)
        if isNew { trim() }
    }

    /// Everything, for a device that has disconnected.
    static func clear() { try? FileManager.default.removeItem(at: folder) }

    /// Keeps the chats loaded most recently, each with its calls.
    static func trim(to most: Int = most, in folder: URL = folder) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let calls = "%2Ecalls"
        let chats = Dictionary(grouping: files) { url in
            let name = url.lastPathComponent
            return name.hasSuffix(calls) ? String(name.dropLast(calls.count)) : name
        }
        guard chats.count > most else { return }
        func saved(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        let oldest = chats.values.map { files in (files: files, at: files.map(saved).max() ?? .distantPast) }.sorted { $0.at > $1.at }
        for chat in oldest.dropFirst(most) { chat.files.forEach { try? FileManager.default.removeItem(at: $0) } }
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

    /// The saved rows of whichever of these chats mention `words`, without making lines of them. Most chats are
    /// passed over by their bytes alone. Stops between chats once cancelled or after `limit`.
    @concurrent static func rows(in sessions: [String], mentioning words: String, within limit: Duration = .seconds(1)) async -> [TranscriptMessage] {
        let wanted = Data(words.utf8), end = ContinuousClock.now + limit
        var rows: [TranscriptMessage] = []
        for session in sessions {
            guard !Task.isCancelled, ContinuousClock.now < end else { break }
            guard let data = try? Data(contentsOf: file(session)), data.range(of: wanted) != nil else { continue }
            rows += (try? JSONDecoder().decode(TranscriptPage.self, from: data))?.data ?? []
        }
        return rows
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
