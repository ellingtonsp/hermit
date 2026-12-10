import Foundation

/// Turns a tool's identifier into a link. `url` can use `$0` for the match and `$1` for its groups.
struct LinkRule: Codable, Equatable, Sendable {
    let pattern: String
    let url: String
}

/// Links what agents mention but don't link, so rich links don't depend on each model's habits.
/// This only changes what's shown, never the message itself.
enum AutoLinks {
    private static let key = "linkRules"
    /// NSCache is thread-safe, though it isn't marked Sendable.
    nonisolated(unsafe) private static let cache = NSCache<NSString, NSString>()
    private static let protected = try! NSRegularExpression(pattern: #"`[^`\n]*`|\[[^\]\n]*\]\([^)\n]*\)|https?://[^\s<>)\]]+"#)
    private static let bareURL = try! NSRegularExpression(pattern: #"https?://[^\s<>)\]]+"#)

    static var rules: [LinkRule] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([LinkRule].self, from: data)) ?? []
    }

    static func save(_ rules: [LinkRule]) {
        guard rules != self.rules else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: key)
        cache.removeAllObjects()
        MarkdownDocument.clearCache()
    }

    /// After a setting that changes what gets linked.
    static func refresh() {
        cache.removeAllObjects()
        MarkdownDocument.clearCache()
        MessageRendering.clearCache()
    }

    /// Cached, because this runs on every redraw of every line.
    static func display(_ text: String) -> String {
        if let known = cache.object(forKey: text as NSString) { return known as String }
        let linked = apply(text, rules: rules)
        cache.setObject(linked as NSString, forKey: text as NSString)
        return linked
    }

    static func apply(_ text: String, rules: [LinkRule]) -> String {
        var result = linkBareURLs(text)
        if Integrations.isOn(Integrations.files) { result = FileLinks.link(result) }
        for rule in rules {
            guard rule.url.hasPrefix("https://"), let regex = try? NSRegularExpression(pattern: rule.pattern) else { continue }
            result = outsideProtected(result) { gap in
                let template = "[$0](" + rule.url + ")"
                return regex.stringByReplacingMatches(in: gap, range: NSRange(gap.startIndex..., in: gap), withTemplate: template)
            }
        }
        return result
    }

    /// A short name for a pasted address, so it reads like the rest of the links.
    static func label(for url: URL) -> String {
        let parts = url.pathComponents.filter { $0 != "/" }
        let host = (url.host() ?? "").replacing(/^www\./, with: "")
        if host == "linear.app", let index = parts.firstIndex(of: "issue"), parts.count > index + 1 { return parts[index + 1] }
        if host == "github.com", parts.count >= 4, ["pull", "issues"].contains(parts[2]) { return "\(parts[0])/\(parts[1])#\(parts[3])" }
        if host == "github.com", parts.count >= 2 { return "\(parts[0])/\(parts[1])" }
        return host
    }

    private static func linkBareURLs(_ text: String) -> String {
        let code = try! NSRegularExpression(pattern: #"`[^`\n]*`|\[[^\]\n]*\]\([^)\n]*\)"#)
        var result = "", position = text.startIndex
        for match in code.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result += linkURLs(in: String(text[position..<range.lowerBound])) + text[range]
            position = range.upperBound
        }
        return result + linkURLs(in: String(text[position...]))
    }

    private static func linkURLs(in text: String) -> String {
        var result = "", position = text.startIndex
        for match in bareURL.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard var range = Range(match.range, in: text) else { continue }
            // A sentence's closing punctuation isn't part of the address.
            while let last = text[range].last, ".,;:!?'\"".contains(last) {
                range = range.lowerBound..<text.index(before: range.upperBound)
            }
            let address = String(text[range])
            guard let url = URL(string: address), url.host() != nil else { continue }
            result += text[position..<range.lowerBound] + "[\(label(for: url))](\(address))"
            position = range.upperBound
        }
        return result + text[position...]
    }

    private static func outsideProtected(_ text: String, change: (String) -> String) -> String {
        var result = "", position = text.startIndex
        for match in protected.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result += change(String(text[position..<range.lowerBound])) + text[range]
            position = range.upperBound
        }
        return result + change(String(text[position...]))
    }
}
