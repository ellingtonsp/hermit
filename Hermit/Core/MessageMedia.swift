import Foundation

/// Finds the pictures a bot sent in its message. Hermes's own way is a `MEDIA:<path>` tag, which the chat
/// apps it delivers to strip and upload; a bot may also name an image file or write a markdown image. This
/// runs where a message is parsed, so a streaming reply, a reloaded one and every screen agree.
enum MessageMedia {
    /// Settings → Features → Images in chat.
    static let key = "chat.inlineImages"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    struct Options: Sendable, Equatable {
        /// Off leaves every message exactly as it was written.
        var images: Bool
        /// Whether a file's name in the text is a link, which is also when a named image is shown.
        var namedPaths: Bool

        static var current: Options { .init(images: isOn, namedPaths: Integrations.isOn(Integrations.files)) }
    }

    struct Item: Hashable, Sendable {
        enum Source: Hashable, Sendable {
            /// A file on the Mac, by the path or name the bot wrote.
            case path(String)
            case remote(URL)
        }

        let source: Source
        let alt: String

        var key: String {
            switch source {
            case .path(let path): "path:" + path
            case .remote(let url): url.absoluteString
            }
        }

        var name: String {
            switch source {
            case .path(let path): path.split(separator: "/").last.map(String.init) ?? path
            case .remote(let url): url.lastPathComponent.isEmpty || url.lastPathComponent == "/" ? (url.host() ?? "Image") : url.lastPathComponent
            }
        }

        var isGIF: Bool { name.lowercased().hasSuffix(".gif") }

        /// What a tap opens: the same link a file's name is, or the picture's own address.
        var link: URL? {
            switch source {
            case .path(let path): FileLinks.url(for: path)
            case .remote(let url): url
            }
        }
    }

    /// The kinds the Mac hands over as pictures.
    static let imageEndings = ["png", "jpg", "jpeg", "gif", "webp", "heic"]
    /// Every ending Hermes delivers as an attachment, longest first so `.md` never wins over `.markdown`.
    private static let tagEndings = (imageEndings + [
        "bmp", "tiff", "svg", "mp4", "mov", "avi", "mkv", "webm", "3gp", "mp3", "m2a", "wav", "ogg", "opus", "m4a", "flac",
        "pdf", "docx", "doc", "odt", "rtf", "txt", "md", "markdown", "log", "epub", "xlsx", "xls", "ods", "csv", "tsv", "json",
        "xml", "yaml", "yml", "kmz", "kml", "geojson", "gpx", "pptx", "ppt", "odp", "key", "zip", "tar", "gz", "tgz", "bz2",
        "xz", "7z", "rar", "apk", "ipa", "html", "htm",
    ]).sorted { $0.count > $1.count }

    private static let imageEnding = "\\.(?i:" + imageEndings.joined(separator: "|") + ")"
    /// Hermes's own rule (`MEDIA_TAG_CLEANUP_RE`), without Windows paths: up to three quote or emphasis marks
    /// each side, a path in backticks or quotes or a bare one from `/` or `~/` to a known ending, and another
    /// tag straight after it as a boundary. A full stop that ends the sentence goes with it.
    private static let tag = try! NSRegularExpression(pattern:
        "[`\"'*_]{0,3}MEDIA:\\s*(`[^`\\n]+?`|\"[^\"\\n]+?\"|'[^'\\n]+?'|(?:~/|/)\\S+?(?:[^\\S\\n]+\\S+?)*?\\.(?i:"
        + tagEndings.joined(separator: "|") + "))(?=[\\s`\"'*_,;:)\\]}\\[]|MEDIA:|\\.(?:\\s|$)|$)[`\"'*_]{0,3}\\.?")
    private static let flag = try! NSRegularExpression(pattern: #"\[\[(?:audio_as_voice|as_document)\]\]"#)
    private static let image = try! NSRegularExpression(
        pattern: #"!\[([^\]\n]*)\]\(\s*(<[^>\n]+>|[^()\s<>]+)(?:\s+"[^"\n]*")?\s*\)"#)
    /// A picture written into the text itself. Hermes's API server swaps a tag for one of these in a run's
    /// final text, megabytes long, and it is never something to read.
    private static let dataImage = try! NSRegularExpression(pattern: #"!\[[^\]\n]*\]\(\s*data:[^()\s]*\s*\)"#)
    private static let code = try! NSRegularExpression(pattern: #"`[^`\n]*`"#)
    private static let link = try! NSRegularExpression(pattern: #"\[[^\]\n]*\]\([^)\n]*\)"#)
    /// The same shapes `FileLinks` makes into links, for pictures only.
    private static let codeFile = try! NSRegularExpression(
        pattern: "^`((?:~|\\.{1,2})?/?[\\w.@+-]+(?:/[\\w.@+ -]+)*" + imageEnding + ")`$")
    private static let barePath = try! NSRegularExpression(
        pattern: "(?<![\\w/.~:])(?:~/|/)[\\w.@+-]+(?:/[\\w.@+-]+)*" + imageEnding + "(?![\\w/])")
    private static let anyImageEnding = try! NSRegularExpression(pattern: imageEnding)
    private static let scheme = try! NSRegularExpression(pattern: "^[A-Za-z][A-Za-z0-9+.-]*:")
    /// The start of a tag still arriving, alone on its line.
    private static let tagPrefix = try! NSRegularExpression(pattern: "^\\s*[`\"'*_]{0,3}M(?:E(?:D(?:I(?:A)?)?)?)?$")
    private static let openTag = try! NSRegularExpression(pattern: "[`\"'*_]{0,3}MEDIA:")
    private static let openImage = try! NSRegularExpression(pattern: #"!\[[^\]\n]*(?:\]\([^)\n]*)?$"#)

    private static func ending(_ path: String) -> String {
        path.split(separator: ".").last.map { $0.lowercased() } ?? ""
    }

    private static func isImage(_ path: String) -> Bool { path.contains(".") && imageEndings.contains(ending(path)) }

    /// One line of a message, outside any code block: the line without its tags, and the pictures it named.
    static func take(from line: String, options: Options = .current) -> (text: String, items: [Item]) {
        guard options.images else { return (line, []) }
        let source = line as NSString
        let whole = NSRange(location: 0, length: source.length)
        let hasTag = line.contains("MEDIA:"), hasImage = line.contains("!["), hasFlag = line.contains("[[")
        let hasName = options.namedPaths && anyImageEnding.firstMatch(in: line, range: whole) != nil
        guard hasTag || hasImage || hasFlag || hasName else { return (line, []) }

        // Inline code is meant literally, so it's blanked before anything is looked for. Two things are kept:
        // a path quoted in backticks after its tag, and a whole tag written as code on a line of its own,
        // which is how models often format one. A tag in code inside a sentence is someone explaining tags.
        let masked = NSMutableString(string: line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var spans: [NSRange] = []
        for match in code.matches(in: line, range: whole) {
            spans.append(match.range)
            let lead = source.substring(with: NSRange(location: max(0, match.range.location - 10), length: min(10, match.range.location)))
            if lead.range(of: #"MEDIA:\s*$"#, options: .regularExpression) != nil { continue }
            if trimmed.hasPrefix("`MEDIA:"), source.substring(with: match.range) == trimmed { continue }
            blank(masked, match.range)
        }
        let scan = masked as String

        var cuts: [(range: NSRange, with: String)] = []
        var found: [(at: Int, item: Item)] = []
        func overlaps(_ range: NSRange) -> Bool { cuts.contains { NSIntersectionRange($0.range, range).length > 0 } }

        if hasTag {
            for match in tag.matches(in: scan, range: whole) {
                var path = source.substring(with: match.range(at: 1))
                if let first = path.first, "`\"'".contains(first), path.count >= 2 { path = String(path.dropFirst().dropLast()) }
                path = path.trimmingCharacters(in: .whitespaces)
                guard path.hasPrefix("/") || path.hasPrefix("~/"), tagEndings.contains(ending(path)) else { continue }
                if isImage(path) {
                    cuts.append((match.range, ""))
                    found.append((match.range.location, Item(source: .path(path), alt: "")))
                } else {
                    // Not a picture: its name, as a link where files open.
                    let name = path.split(separator: "/").last.map(String.init) ?? path
                    let shown = options.namedPaths ? FileLinks.url(for: path).map { "[\(name)](\($0.absoluteString))" } ?? name : name
                    cuts.append((match.range, shown))
                }
            }
        }
        if hasFlag {
            for match in flag.matches(in: scan, range: whole) where !overlaps(match.range) { cuts.append((match.range, "")) }
        }
        if hasImage {
            for match in image.matches(in: scan, range: whole) where !overlaps(match.range) {
                var target = source.substring(with: match.range(at: 2))
                if target.hasPrefix("<"), target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
                let alt = source.substring(with: match.range(at: 1))
                if target.hasPrefix("data:") {
                    cuts.append((match.range, ""))
                } else if scheme.firstMatch(in: target, range: NSRange(location: 0, length: (target as NSString).length)) != nil {
                    guard let url = URL(string: target), url.scheme?.lowercased() == "https", url.host()?.isEmpty == false else { continue }
                    cuts.append((match.range, ""))
                    found.append((match.range.location, Item(source: .remote(url), alt: alt)))
                } else if isImage(target) {
                    cuts.append((match.range, ""))
                    found.append((match.range.location, Item(source: .path(target), alt: alt)))
                }
            }
        }
        if hasName {
            for span in spans where !overlaps(span) {
                let text = source.substring(with: span)
                guard let match = codeFile.firstMatch(in: text, range: NSRange(location: 0, length: span.length)) else { continue }
                found.append((span.location, Item(source: .path((text as NSString).substring(with: match.range(at: 1))), alt: "")))
            }
            // Links and whatever was cut are out of bounds for a bare path.
            let open = NSMutableString(string: scan)
            for match in link.matches(in: scan, range: whole) { blank(open, match.range) }
            for cut in cuts { blank(open, cut.range) }
            for match in barePath.matches(in: open as String, range: whole) {
                found.append((match.range.location, Item(source: .path(source.substring(with: match.range)), alt: "")))
            }
        }

        let items = found.sorted { $0.at < $1.at }.map(\.item)
        guard !cuts.isEmpty else { return (line, items) }
        var text = "", position = 0
        for cut in cuts.sorted(by: { $0.range.location < $1.range.location }) where cut.range.location >= position {
            text += source.substring(with: NSRange(location: position, length: cut.range.location - position)) + cut.with
            position = cut.range.location + cut.range.length
        }
        text += source.substring(from: position)
        // A cut leaves the spaces from both sides of it.
        text = text.replacing(/[ \t]{2,}/, with: " ").trimmingCharacters(in: .whitespaces)
        return (text, items)
    }

    private static func blank(_ text: NSMutableString, _ range: NSRange) {
        text.replaceCharacters(in: range, with: String(repeating: " ", count: range.length))
    }

    // MARK: Previews and speech

    private static func stripped(_ text: String, options: Options) -> (text: String, pictures: Int) {
        guard text.contains("MEDIA:") || text.contains("![") || text.contains("[[") else { return (text, 0) }
        var kept: [String] = []
        var inCode = false, pictures = 0
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCode.toggle()
                kept.append(line)
            } else if inCode {
                kept.append(line)
            } else if options.images {
                let taken = take(from: line, options: .init(images: true, namedPaths: false))
                pictures += taken.items.count
                // A line that was only a tag goes entirely.
                if taken.text.isEmpty, !line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                kept.append(taken.text)
            } else {
                kept.append(dataImage.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: ""))
            }
        }
        let joined = kept.joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (joined, pictures)
    }

    /// A reply as words alone, for a preview, a spoken reply, Copy and Reply. A picture written into the text
    /// as data is dropped whatever the setting, since it was megabytes of letters nobody should see.
    static func plain(_ text: String, options: Options = .current) -> String {
        stripped(text, options: options).text
    }

    /// A reply's words for the inbox, or a few words in their place when the reply was only pictures.
    static func preview(_ text: String, options: Options = .current) -> String {
        let (words, pictures) = stripped(text, options: options)
        guard words.isEmpty, pictures > 0 else { return words }
        return pictures == 1 ? "Sent a picture" : "Sent \(pictures) pictures"
    }

    // MARK: While a reply streams

    /// The part of a reply still being written, without a tag or image link that hasn't finished arriving, so
    /// a path never flashes up before its picture. A finished tag at the end stays, and shows at once.
    static func heldBack(_ tail: String, options: Options = .current) -> String {
        guard options.images, tail.components(separatedBy: "```").count % 2 == 1 else { return tail }
        let start = tail.lastIndex(of: "\n").map(tail.index(after:)) ?? tail.startIndex
        var line = String(tail[start...])
        func range(_ regex: NSRegularExpression, last: Bool = false) -> Range<String.Index>? {
            let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
            return (last ? matches.last : matches.first).flatMap { Range($0.range, in: line) }
        }
        if line.contains("!["), let open = range(openImage) { line.removeSubrange(open.lowerBound...) }
        if line.contains("MEDIA:"), let open = range(openTag, last: true) {
            let done = tag.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { Range($0.range, in: line) }
            if !done.contains(where: { $0.overlaps(open) }) { line.removeSubrange(open.lowerBound...) }
        } else if range(tagPrefix) != nil {
            line = ""
        }
        return String(tail[..<start]) + line
    }
}
