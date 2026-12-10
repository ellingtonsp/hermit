import Foundation

/// Which parts of markdown source get which look. The text itself is never changed by styling.
struct MarkdownSpan: Equatable {
    enum Kind: Equatable { case heading(Int), bold, italic, code, codeBlock, marker, frontmatter, delimiter, quote }
    let kind: Kind
    let range: NSRange
}

enum MarkdownSyntax {
    private static let bold = try! NSRegularExpression(pattern: #"\*\*(?=\S)(.+?)(?<=\S)\*\*"#)
    private static let starItalic = try! NSRegularExpression(pattern: #"(?<![*\w])\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?![*\w])"#)
    private static let lineItalic = try! NSRegularExpression(pattern: #"(?<![\w_])_(?=[^\s_])(.+?)(?<=[^\s_])_(?![\w_])"#)
    private static let code = try! NSRegularExpression(pattern: #"`[^`]+`"#)
    private static let heading = try! NSRegularExpression(pattern: #"^(#{1,6})\s"#)
    private static let list = try! NSRegularExpression(pattern: #"^\s*([-*+]|\d+\.)\s"#)
    private static let quote = try! NSRegularExpression(pattern: #"^\s*>\s?"#)

    static func spans(in text: String) -> [MarkdownSpan] {
        let source = text as NSString
        var result: [MarkdownSpan] = []
        var inCode = false
        var inFrontmatter = false
        var isFirst = true
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: .byLines) { line, range, _, _ in
            guard let line else { return }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            defer { isFirst = false }
            if isFirst, trimmed == "---" {
                inFrontmatter = true
                result.append(MarkdownSpan(kind: .frontmatter, range: range))
            } else if inFrontmatter {
                result.append(MarkdownSpan(kind: .frontmatter, range: range))
                if trimmed == "---" { inFrontmatter = false }
            } else if trimmed.hasPrefix("```") {
                inCode.toggle()
                result.append(MarkdownSpan(kind: .codeBlock, range: range))
            } else if inCode {
                result.append(MarkdownSpan(kind: .codeBlock, range: range))
            } else if trimmed == "§" {
                result.append(MarkdownSpan(kind: .delimiter, range: range))
            } else {
                styleLine(source, range, into: &result)
            }
        }
        return result
    }

    private static func styleLine(_ source: NSString, _ range: NSRange, into result: inout [MarkdownSpan]) {
        let line = source.substring(with: range)
        let whole = NSRange(location: 0, length: range.length)
        func absolute(_ inner: NSRange) -> NSRange { NSRange(location: range.location + inner.location, length: inner.length) }
        if let match = heading.firstMatch(in: line, range: whole) {
            result.append(MarkdownSpan(kind: .heading(match.range(at: 1).length), range: range))
            result.append(MarkdownSpan(kind: .marker, range: absolute(match.range)))
        } else if let match = list.firstMatch(in: line, range: whole) {
            result.append(MarkdownSpan(kind: .marker, range: absolute(match.range(at: 1))))
        } else if let match = quote.firstMatch(in: line, range: whole) {
            result.append(MarkdownSpan(kind: .quote, range: range))
            result.append(MarkdownSpan(kind: .marker, range: absolute(match.range)))
        }
        let codes = code.matches(in: line, range: whole).map(\.range)
        for inner in codes {
            result.append(MarkdownSpan(kind: .code, range: absolute(inner)))
            result.append(MarkdownSpan(kind: .marker, range: absolute(NSRange(location: inner.location, length: 1))))
            result.append(MarkdownSpan(kind: .marker, range: absolute(NSRange(location: NSMaxRange(inner) - 1, length: 1))))
        }
        for (regex, kind, width) in [(bold, MarkdownSpan.Kind.bold, 2), (starItalic, .italic, 1), (lineItalic, .italic, 1)] {
            for match in regex.matches(in: line, range: whole)
            where !codes.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                result.append(MarkdownSpan(kind: kind, range: absolute(match.range)))
                result.append(MarkdownSpan(kind: .marker, range: absolute(NSRange(location: match.range.location, length: width))))
                result.append(MarkdownSpan(kind: .marker, range: absolute(NSRange(location: NSMaxRange(match.range) - width, length: width))))
            }
        }
    }
}

/// One edit to markdown source: what to replace, and where the selection lands afterwards.
struct MarkdownChange: Equatable {
    let range: NSRange
    let text: String
    let selection: NSRange
}

enum MarkdownEdit {
    /// Adds or removes a marker such as ** around the selection, or at the caret.
    static func wrap(_ text: String, _ selection: NSRange, marker: String) -> MarkdownChange {
        let source = text as NSString
        let width = (marker as NSString).length
        let chosen = source.substring(with: selection)
        let start = selection.location - width
        let end = NSMaxRange(selection)
        if start >= 0, end + width <= source.length,
           source.substring(with: NSRange(location: start, length: width)) == marker,
           source.substring(with: NSRange(location: end, length: width)) == marker {
            return MarkdownChange(range: NSRange(location: start, length: selection.length + width * 2), text: chosen,
                                  selection: NSRange(location: start, length: selection.length))
        }
        return MarkdownChange(range: selection, text: marker + chosen + marker,
                              selection: NSRange(location: selection.location + width, length: selection.length))
    }

    /// Inline code, or a fenced block when the selection spans lines.
    static func code(_ text: String, _ selection: NSRange) -> MarkdownChange {
        let chosen = (text as NSString).substring(with: selection)
        guard chosen.contains("\n") else { return wrap(text, selection, marker: "`") }
        let fence = "```\n"
        return MarkdownChange(range: selection, text: fence + chosen + "\n```",
                              selection: NSRange(location: selection.location + 4, length: selection.length))
    }

    /// Cycles the line through #, ## and ###, then back to plain.
    static func heading(_ text: String, _ selection: NSRange) -> MarkdownChange {
        let source = text as NSString
        let line = contentRange(source, source.lineRange(for: NSRange(location: selection.location, length: 0)))
        let content = source.substring(with: line)
        let level = content.prefix { $0 == "#" }.count
        let hasHeading = level > 0 && level <= 6 && content.dropFirst(level).first == " "
        let oldWidth = hasHeading ? level + 1 : 0
        let newLevel = hasHeading ? (level >= 3 ? 0 : level + 1) : 1
        let prefix = newLevel == 0 ? "" : String(repeating: "#", count: newLevel) + " "
        let caret = max(line.location, selection.location - oldWidth) + (prefix as NSString).length
        return MarkdownChange(range: NSRange(location: line.location, length: oldWidth), text: prefix,
                              selection: NSRange(location: caret, length: 0))
    }

    /// Turns every selected line into a bullet, or back when they all already are.
    static func bullet(_ text: String, _ selection: NSRange) -> MarkdownChange {
        let source = text as NSString
        let block = contentRange(source, source.lineRange(for: selection))
        let lines = source.substring(with: block).components(separatedBy: "\n")
        let filled = lines.filter { !$0.isEmpty }
        let remove = !filled.isEmpty && filled.allSatisfy { $0.hasPrefix("- ") }
        let changed = lines.map { line in
            if line.isEmpty { return line }
            if remove { return String(line.dropFirst(2)) }
            return line.hasPrefix("- ") ? line : "- " + line
        }.joined(separator: "\n")
        let length = (changed as NSString).length
        let after = selection.length == 0
            ? NSRange(location: max(block.location, selection.location + length - block.length), length: 0)
            : NSRange(location: block.location, length: length)
        return MarkdownChange(range: block, text: changed, selection: after)
    }

    /// A memory entry divider, on its own line after the current one.
    static func entryDivider(_ text: String, _ selection: NSRange) -> MarkdownChange {
        let source = text as NSString
        let line = contentRange(source, source.lineRange(for: NSRange(location: NSMaxRange(selection), length: 0)))
        let end = NSMaxRange(line)
        let insert = line.length == 0 ? "§\n" : "\n§\n"
        return MarkdownChange(range: NSRange(location: end, length: 0), text: insert,
                              selection: NSRange(location: end + (insert as NSString).length, length: 0))
    }

    /// What Return does at the end of a list item: starts the next one, or ends the list if it's empty.
    static func continuation(_ text: String, _ selection: NSRange) -> MarkdownChange? {
        guard selection.length == 0 else { return nil }
        let source = text as NSString
        let line = contentRange(source, source.lineRange(for: selection))
        guard NSMaxRange(line) == selection.location,
              let match = source.substring(with: line).wholeMatch(of: /(\s*)([-*+]|(\d+)\.)\s(.*)/) else { return nil }
        if match.4.isEmpty {
            return MarkdownChange(range: line, text: "", selection: NSRange(location: line.location, length: 0))
        }
        let marker = match.3.flatMap { Int($0) }.map { "\($0 + 1)." } ?? String(match.2)
        let insert = "\n\(match.1)\(marker) "
        return MarkdownChange(range: selection, text: insert,
                              selection: NSRange(location: selection.location + (insert as NSString).length, length: 0))
    }

    private static func contentRange(_ source: NSString, _ line: NSRange) -> NSRange {
        var length = line.length
        while length > 0, [10, 13].contains(source.character(at: line.location + length - 1)) { length -= 1 }
        return NSRange(location: line.location, length: length)
    }
}

/// How a bot's file reads once its machinery is out of the way.
struct BotFileReading: Equatable {
    var description: String?
    var sections: [String]

    init(path: String, content: String) {
        var body = content
        if path.hasSuffix("SKILL.md"), let match = content.prefixMatch(of: /---[ \t]*\n([\s\S]*?)\n---[ \t]*(?:\n|$)/) {
            body = String(content[match.range.upperBound...])
            description = String(match.1).firstMatch(of: /(?m)^description:[ \t]*(.+)$/)
                .map { String($0.1).trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }
                .flatMap { [">", "|", ">-", "|-"].contains($0) ? nil : $0 }
        }
        sections = path.hasPrefix("memories/")
            ? body.split(separator: /\n\s*§\s*\n/).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            : [body.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }
    }
}
