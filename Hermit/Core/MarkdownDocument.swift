import Foundation

/// A message's markdown, parsed once and safe to prepare away from the main thread.
struct MarkdownDocument: Sendable {
    enum Block: Sendable, Equatable {
        case paragraph(AttributedString)
        case heading(AttributedString)
        case bullet(AttributedString)
        case numbered(String, AttributedString)
        case code(String)
        case table(header: [AttributedString], rows: [[AttributedString]])
        /// Pictures the bot sent, where it named them.
        case media([MessageMedia.Item])
    }

    let blocks: [Block]
    /// Every linked site, so its icon can be fetched.
    let hosts: [String]

    /// Streaming text skips auto-linking, so a half-typed ID doesn't flicker into a link.
    init(_ text: String, autoLink: Bool = true, media: MessageMedia.Options = .current) {
        let blocks = Self.normalised(Self.parse(text, autoLink: autoLink, media: media))
        self.blocks = blocks
        hosts = blocks.flatMap(Self.inlines).flatMap { $0.runs.compactMap { $0.link?.host() } }
    }

    private final class Box: Sendable {
        let document: MarkdownDocument
        init(_ document: MarkdownDocument) { self.document = document }
    }

    /// NSCache is thread-safe, though it isn't marked Sendable.
    nonisolated(unsafe) private static let cache = NSCache<NSString, Box>()

    static func cached(_ text: String) -> MarkdownDocument {
        if let known = cache.object(forKey: text as NSString) { return known.document }
        let document = MarkdownDocument(text)
        cache.setObject(Box(document), forKey: text as NSString)
        return document
    }

    /// Parses messages ahead of time, so opening a chat doesn't have to.
    static func prepare(_ texts: [String]) {
        guard !texts.isEmpty else { return }
        Task.detached(priority: .utility) {
            for text in texts { _ = cached(text) }
        }
    }

    /// Auto-link rules changed, so links may be different now.
    static func clearCache() { cache.removeAllObjects() }

    private static func inlines(_ block: Block) -> [AttributedString] {
        switch block {
        case .paragraph(let text), .heading(let text), .bullet(let text), .numbered(_, let text): [text]
        case .code, .media: []
        case .table(let header, let rows): header + rows.flatMap { $0 }
        }
    }

    private static func inline(_ raw: String, autoLink: Bool) -> AttributedString {
        let source = autoLink ? AutoLinks.display(raw) : raw
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(raw)
    }

    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// A row like `|---|:--:|` is what makes the line above it a table header.
    private static func isDivider(_ line: String) -> Bool {
        line.contains("-") && line.contains("|") && line.allSatisfy { "|-: ".contains($0) }
    }

    /// Pictures in neighbouring blocks share one grid, and a picture named twice shows once: the first
    /// time, so that what a streaming reply has already shown never changes as more of it arrives.
    static func normalised(_ blocks: [Block]) -> [Block] {
        guard blocks.contains(where: { if case .media = $0 { true } else { false } }) else { return blocks }
        var result: [Block] = []
        var keys = Set<String>(), names: [String: Bool] = [:]
        for block in blocks {
            guard case .media(let items) = block else {
                result.append(block)
                continue
            }
            let fresh = items.filter { item in
                guard keys.insert(item.key).inserted else { return false }
                guard case .path(let path) = item.source else { return true }
                // `chart.png` and `/full/path/chart.png` are the same picture said two ways.
                let bare = !path.contains("/")
                if let earlier = names[item.name], earlier || bare { return false }
                names[item.name] = bare
                return true
            }
            if fresh.isEmpty { continue }
            if case .media(let before)? = result.last {
                result[result.count - 1] = .media(before + fresh)
            } else {
                result.append(.media(fresh))
            }
        }
        return result
    }

    private static func parse(_ text: String, autoLink: Bool, media: MessageMedia.Options) -> [Block] {
        var result: [Block] = []
        var paragraph: [String] = []
        /// Pictures named in the paragraph being gathered, which go under it.
        var pending: [MessageMedia.Item] = []
        var code: [String]?
        func styled(_ raw: String) -> AttributedString { inline(raw, autoLink: autoLink) }

        func flush() {
            if !paragraph.isEmpty { result.append(.paragraph(styled(paragraph.joined(separator: "\n")))) }
            paragraph = []
            if !pending.isEmpty { result.append(.media(pending)) }
            pending = []
        }

        let sourceLines = text.components(separatedBy: "\n")
        var index = -1
        while index + 1 < sourceLines.count {
            index += 1
            let raw = sourceLines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)
            if code == nil, line.contains("|"), index + 1 < sourceLines.count, isDivider(sourceLines[index + 1]) {
                flush()
                let header = cells(line)
                var rows: [[AttributedString]] = []
                index += 2
                while index < sourceLines.count, sourceLines[index].contains("|") {
                    var row = cells(sourceLines[index])
                    row += Array(repeating: "", count: max(0, header.count - row.count))
                    rows.append(row.prefix(header.count).map(styled))
                    index += 1
                }
                index -= 1
                result.append(.table(header: header.map(styled), rows: rows))
            } else if line.hasPrefix("```") {
                if let lines = code {
                    result.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
            } else if code != nil {
                code?.append(raw)
            } else {
                // Tags come out of the line first, so a picture's path is never read as text.
                let taken = media.images ? MessageMedia.take(from: line, options: media) : (text: line, items: [])
                let line = taken.text
                if line.isEmpty {
                    flush()
                    if !taken.items.isEmpty { result.append(.media(taken.items)) }
                } else if line.hasPrefix("#") {
                    flush()
                    result.append(.heading(styled(line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))))
                    if !taken.items.isEmpty { result.append(.media(taken.items)) }
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    flush()
                    result.append(.bullet(styled(String(line.dropFirst(2)))))
                    if !taken.items.isEmpty { result.append(.media(taken.items)) }
                } else if let match = line.firstMatch(of: /^(\d+)\.\s+(.*)$/) {
                    flush()
                    result.append(.numbered(String(match.1), styled(String(match.2))))
                    if !taken.items.isEmpty { result.append(.media(taken.items)) }
                } else {
                    paragraph.append(line)
                    pending += taken.items
                }
            }
        }
        if let code { result.append(.code(code.joined(separator: "\n"))) }
        flush()
        return result
    }
}
