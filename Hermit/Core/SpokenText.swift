import Foundation

/// Words a bot wrote for reading, made fit for listening: no markdown, links, tables, code or emoji.
enum SpokenText {
    /// `text` as sentences on one line. `leftOut` is true when a table, code or a picture was dropped.
    static func clean(_ text: String) -> (text: String, leftOut: Bool) {
        let words = MessageMedia.plain(text, options: .init(images: true, namedPaths: false))
        var leftOut = words != text.trimmingCharacters(in: .whitespacesAndNewlines) && text.contains(/MEDIA:|!\[/)
        let lines = words.components(separatedBy: .newlines)
        let tables = tableLines(lines)
        let code = codeLines(lines)
        var kept: [(text: String, starts: Bool, ends: Bool)] = []
        for (index, raw) in lines.enumerated() {
            if code.contains(index) || tables.contains(index) { leftOut = true; endLast(&kept); continue }
            if isFence(raw) { endLast(&kept); continue }
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.wholeMatch(of: /([-*_=]\s*){3,}/) != nil { endLast(&kept); continue }
            line = line.replacing(/^(>\s*)+/, with: "")
            let heading = line.prefixMatch(of: /#{1,6}\s+/) != nil
            let bullet = line.prefixMatch(of: /([-*+•]|\d{1,2}[.)])\s+/) != nil
            line = line.replacing(/^#{1,6}\s+/, with: "").replacing(/^([-*+•]|\d{1,2}[.)])\s+(\[[ xX]\]\s+)?/, with: "")
            line = inline(line)
            guard line.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            kept.append((line, heading || bullet, heading))
        }
        endLast(&kept)
        var said = ""
        for (index, line) in kept.enumerated() {
            let ends = line.ends || index + 1 == kept.count || kept[index + 1].starts
            said += (said.isEmpty ? "" : " ") + (ends && kept.count > 1 ? sentence(line.text) : line.text)
        }
        return (said, leftOut)
    }

    /// The first part of a message, cut between sentences. `more` is true when something isn't in it.
    static func shortened(_ text: String, limit: Int) -> (text: String, more: Bool) {
        let whole = clean(text)
        let parts = CallSession.pieces(whole.text, limit: limit)
        return (parts.first ?? "", parts.count > 1 || whole.leftOut)
    }

    /// A card's title, cut between words.
    static func title(_ text: String, limit: Int = 60) -> String {
        let whole = clean(text).text
        guard whole.count > limit else { return whole }
        let cut = whole.prefix(limit)
        let words = cut.lastIndex(where: \.isWhitespace).map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.-")) + "…"
    }

    /// With a full stop, unless it already ends on something a voice pauses at.
    static func sentence(_ text: String) -> String {
        guard let last = text.last(where: { !"\"'”’)".contains($0) }), !".!?…:;,".contains(last) else { return text }
        return text + "."
    }

    private static func endLast(_ kept: inout [(text: String, starts: Bool, ends: Bool)]) {
        if !kept.isEmpty { kept[kept.count - 1].ends = true }
    }

    private static func isFence(_ line: String) -> Bool {
        let line = line.trimmingCharacters(in: .whitespaces)
        return line.hasPrefix("```") || line.hasPrefix("~~~")
    }

    /// Every block of code with its fences, paired in order. A last fence with no end would take the rest of the
    /// message with it, so what follows one is read.
    private static func codeLines(_ lines: [String]) -> Set<Int> {
        var found = Set<Int>()
        var opened: Int?
        for index in lines.indices where isFence(lines[index]) {
            if let start = opened { found.formUnion(start...index) }
            opened = opened == nil ? index : nil
        }
        return found
    }

    /// Rows between pipes, and for a table without outer pipes, those around its line of dashes.
    private static func tableLines(_ lines: [String]) -> Set<Int> {
        var found = Set<Int>()
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.count > 1, line.hasPrefix("|"), line.dropFirst().contains("|") { found.insert(index) }
            guard line.contains("|"), line.contains("-"), line.wholeMatch(of: /[\s|:\-]+/) != nil else { continue }
            found.insert(index)
            if index > 0, lines[index - 1].contains("|") { found.insert(index - 1) }
            for next in lines.indices.dropFirst(index + 1) {
                guard lines[next].contains("|") else { break }
                found.insert(next)
            }
        }
        return found
    }

    private static func inline(_ line: String) -> String {
        let source = line.replacing(/!\[[^\]]*\]\([^)]*\)/, with: "").replacing(/<\/?[a-zA-Z][^>:]*>/, with: "")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let plain = (try? AttributedString(markdown: source, options: options)).map { String($0.characters) } ?? source
        return String(plain.replacing(/<?(https?:\/\/|www\.)[^\s>]*[^\s>.,;:!?)\]]>?/, with: "a link").compactMap(speakable))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(/\s+([.,;:!?])(?=\s|$)/) { $0.output.1 }
    }

    /// Nil for an emoji. A number in a box is its number.
    private static func speakable(_ character: Character) -> Character? {
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return nil }
        if first.isASCII { return scalars.contains("\u{20E3}") ? Character(first) : character }
        if first.properties.isEmojiPresentation || scalars.contains("\u{FE0F}") { return nil }
        // Symbols such as © and ™ count as emoji too, and are words to a voice.
        return first.properties.isEmoji && first.value > 0x238C ? nil : character
    }
}
