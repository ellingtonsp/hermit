import Foundation

/// The last Projects list and each area and project page, so they show at once when opened again and then
/// update. Kept in memory as decoded values, and in Caches for the next launch. iOS may clear the files at any
/// time, which only costs that instant first view.
enum PageCache {
    nonisolated(unsafe) private static var memory: [String: any Sendable] = [:]
    private static let lock = NSLock()

    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "pages")
    }

    private static func file(_ key: String) -> URL {
        folder.appending(path: key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "page")
    }

    /// The last value saved under `key`: from memory, or once per launch from its file.
    static func value<T: Decodable & Sendable>(_ key: String) -> T? {
        lock.lock()
        let held = memory[key]
        lock.unlock()
        if let held { return held as? T }
        guard let data = try? Data(contentsOf: file(key)), let value = try? JSONDecoder().decode(T.self, from: data) else { return nil }
        lock.lock()
        memory[key] = value
        lock.unlock()
        return value
    }

    static func save<T: Sendable>(_ value: T, data: Data, key: String) {
        lock.lock()
        memory[key] = value
        lock.unlock()
        let url = file(key)
        let folder = folder
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Everything, such as after pairing with a different Mac.
    static func clear() {
        lock.lock()
        memory = [:]
        lock.unlock()
        try? FileManager.default.removeItem(at: folder)
    }

    static let projects = "projects"
    static func area(_ name: String) -> String { "area-" + name.lowercased() }
    static func subject(_ name: String) -> String { "subject-" + name.lowercased() }
}
