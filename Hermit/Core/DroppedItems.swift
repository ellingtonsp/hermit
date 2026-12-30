import Foundation
import UniformTypeIdentifiers

/// Something dragged onto a chat from Finder, a browser or another app, and what to do with it.
enum DroppedItem {
    case file(PendingAttachment)
    /// Words or a link, which go in the box.
    case words(String)
    case failed(Problem)

    enum Problem: Error, Equatable {
        case folder, unreadable, tooBig
    }

    enum Kind: Equatable {
        case picture, file, folder, link, words
    }

    /// The most the bridge takes in one file.
    static let most = 25_000_000
    /// The most things taken from one drop.
    static let mostItems = 20

    /// What Finder adds to a file it's dragging. It gives no name and no place on disk.
    private static let finder = "com.apple.finder.node"

    /// A text file and some selected text both say they're text, so what else came along tells them apart.
    static func kind(types given: [String], name: String?) -> Kind? {
        let types = given.compactMap { UTType($0) }
        let onDisk = types.contains(.fileURL) || given.contains(finder) || name?.isEmpty == false
        if types.contains(where: { $0.conforms(to: .folder) }) { return .folder }
        if types.contains(where: isPicture) { return .picture }
        let words = types.contains { $0.conforms(to: .text) }
        let link = types.contains { $0.conforms(to: .url) && !$0.conforms(to: .fileURL) }
        if link, !types.contains(.fileURL), !given.contains(finder) { return .link }
        if words, !onDisk { return .words }
        // A file of a kind the Mac doesn't know still came from somewhere on it.
        return onDisk || types.contains { $0.conforms(to: .item) } ? .file : nil
    }

    /// Drawings such as SVG and PSD go as the files they are.
    private static func isPicture(_ type: UTType) -> Bool {
        [UTType.png, .jpeg, .heic, .heif, .gif, .webP, .tiff, .bmp].contains { type.conforms(to: $0) }
    }

    static func problems(_ found: [Problem], left: Int = 0) -> String? {
        var said: [String] = []
        if found.contains(.folder) { said.append("Folders can't be sent. Drop the files inside instead.") }
        if found.contains(.tooBig) { said.append("Files can be up to 25 MB.") }
        let missed = found.count { $0 == .unreadable }
        if missed > 0 { said.append(missed == 1 ? "Couldn't read one of those." : "Couldn't read \(missed) of those.") }
        if left > 0 { said.append("Only the first \(mostItems) were added.") }
        return said.isEmpty ? nil : said.joined(separator: " ")
    }

    @MainActor
    static func load(_ provider: NSItemProvider) async -> DroppedItem {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        switch kind(types: provider.registeredTypeIdentifiers, name: provider.suggestedName) {
        case nil: return .failed(.unreadable)
        case .folder: return .failed(.folder)
        case .link:
            guard let url = await url(from: provider, .url) else { return .failed(.unreadable) }
            return .words(url.absoluteString)
        case .words:
            let text: String? = await withCheckedContinuation { done in
                _ = provider.loadObject(ofClass: String.self) { text, _ in done.resume(returning: text) }
            }
            return text.map { .words($0) } ?? .failed(.unreadable)
        case .picture:
            let type = types.first(where: isPicture) ?? .image
            // A photo is made smaller before it goes, so it may start out larger than the bridge takes.
            switch await contents(of: provider, as: type, most: most * 8) {
            case .failure(let problem): return .failed(problem)
            case .success(let (data, name)):
                let item = await PendingAttachment.dropped(data, name: name, type: type)
                guard let item else { return .failed(.unreadable) }
                return item.data.count > most ? .failed(.tooBig) : .file(item)
            }
        case .file:
            let type = types.first { !$0.conforms(to: .url) && $0.conforms(to: .item) } ?? .item
            switch await contents(of: provider, as: type, most: most) {
            case .failure(let problem): return .failed(problem)
            case .success(let (data, name)): return .file(PendingAttachment(name: name, data: data))
            }
        }
    }

    /// The name it had, with an ending when what was dragged left it off.
    static func fileName(_ suggested: String?, found: String?, type: UTType) -> String {
        let name = [suggested, found].compactMap { $0 }.first { !$0.isEmpty } ?? "File"
        guard (name as NSString).pathExtension.isEmpty,
              let ending = found.map({ ($0 as NSString).pathExtension }).flatMap({ $0.isEmpty ? nil : $0 }) ?? type.preferredFilenameExtension
        else { return name }
        return "\(name).\(ending)"
    }

    /// Read where it is when the drag says where that is, or from the copy the system hands over.
    @MainActor
    private static func contents(of provider: NSItemProvider, as type: UTType, most: Int) async -> Result<(Data, String), Problem> {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let url = await url(from: provider, .fileURL) {
            let inPlace: Result<(Data, String), Problem> = await Task.detached(priority: .userInitiated) {
                Self.read(url, most: most)
            }.value
            if case .failure(.unreadable) = inPlace {} else { return inPlace }
        }
        let name = provider.suggestedName
        return await withCheckedContinuation { done in
            // The copy is gone once this returns, so it's read here. It often has a made-up name.
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url else { return done.resume(returning: .failure(.unreadable)) }
                switch read(url, most: most) {
                case .failure(let problem): done.resume(returning: .failure(problem))
                case .success(let (data, found)): done.resume(returning: .success((data, fileName(name, found: found, type: type))))
                }
            }
        }
    }

    static func read(_ url: URL, most: Int) -> Result<(Data, String), Problem> {
        let about = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if about?.isDirectory == true { return .failure(.folder) }
        if let size = about?.fileSize, size > most { return .failure(.tooBig) }
        guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
        return .success((data, url.lastPathComponent))
    }

    @MainActor
    private static func url(from provider: NSItemProvider, _ type: UTType) async -> URL? {
        await withCheckedContinuation { done in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                done.resume(returning: data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
            }
        }
    }
}
