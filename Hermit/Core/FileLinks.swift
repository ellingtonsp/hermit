import Foundation

/// Turns the files a bot mentions into links the app can open from the Mac. A bot writes a path or
/// just a name, often in backticks, and neither is any use on a phone as plain text.
enum FileLinks {
    static let scheme = "hermit-file"
    /// Documents and images only, matching what the Mac will hand over.
    static let extensions = ["md", "markdown", "txt", "log", "csv", "tsv", "html", "pdf", "png", "jpg", "jpeg", "gif",
                             "webp", "heic", "docx", "xlsx", "pptx"]
    private static let ending = "\\.(?:" + extensions.joined(separator: "|") + ")"
    /// Code spans and links, which are handled whole or left alone.
    private static let spans = try! NSRegularExpression(pattern: #"`[^`\n]*`|\[[^\]\n]*\]\([^)\n]*\)"#)
    private static let codeFile = try! NSRegularExpression(
        pattern: "^`((?:~|\\.{1,2})?/?[\\w.@+-]+(?:/[\\w.@+ -]+)*" + ending + ")`$", options: .caseInsensitive)
    private static let barePath = try! NSRegularExpression(
        pattern: "(?<![\\w/.~:])(?:~/|/)[\\w.@+-]+(?:/[\\w.@+-]+)*" + ending + "(?![\\w/])", options: .caseInsensitive)

    static func url(for path: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~/")
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(scheme):///open?path=\(encoded)")
    }

    static func path(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "path" }?.value
    }

    /// A path from the top of the disk or the home folder, which can be found without knowing whose it is.
    static func isFull(_ path: String) -> Bool { path.hasPrefix("/") || path.hasPrefix("~") }

    /// Markdown with file names and paths made into links. Everything else is returned as it came.
    static func link(_ text: String) -> String {
        var result = "", position = text.startIndex
        for match in spans.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result += linkPaths(in: String(text[position..<range.lowerBound])) + linkCode(String(text[range]))
            position = range.upperBound
        }
        return result + linkPaths(in: String(text[position...]))
    }

    /// `` `BRIEF.md` `` keeps its look and gains a link.
    private static func linkCode(_ span: String) -> String {
        guard let match = codeFile.firstMatch(in: span, range: NSRange(span.startIndex..., in: span)),
              let range = Range(match.range(at: 1), in: span), let url = url(for: String(span[range])) else { return span }
        return "[\(span)](\(url.absoluteString))"
    }

    /// A full path in running text is shown by its file name, like other links.
    private static func linkPaths(in text: String) -> String {
        var result = "", position = text.startIndex
        for match in barePath.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let url = url(for: String(text[range])) else { continue }
            let name = text[range].split(separator: "/").last.map(String.init) ?? String(text[range])
            result += text[position..<range.lowerBound] + "[\(name)](\(url.absoluteString))"
            position = range.upperBound
        }
        return result + text[position...]
    }
}
