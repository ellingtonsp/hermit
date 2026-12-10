import SwiftUI

/// Block-level markdown for chat bubbles: headings, lists with hanging indents, code, paragraphs.
struct MarkdownText: View {
    let text: String
    /// Skips selection and icon loading, which are too heavy to redo for every revealed word.
    var isStreaming = false
    @AppStorage("chatTextSize") private var textSize = 17.0
    /// 0 while words are arriving, so the newest ones are faint. 1 once they stop, so nothing stays faint.
    @State private var settled = 1.0
    @Environment(\.fileBot) private var fileBot

    private var blocks: [MarkdownDocument.Block] {
        isStreaming ? StreamingMarkdown.blocks(text) : MarkdownDocument.cached(text).blocks
    }

    var body: some View {
        if isStreaming {
            content
                .task(id: text) {
                    if settled != 0 { withAnimation(.easeOut(duration: 0.12)) { settled = 0 } }
                    try? await Task.sleep(for: .milliseconds(160))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.3)) { settled = 1 }
                }
        } else {
            content
                .textSelection(.enabled)
                .task(id: text) { MarkdownDocument.cached(text).hosts.forEach(AppIconCache.shared.load) }
                // A file's name opens from any screen this text is on, not only from a chat.
                .modifier(OpensFileLinks())
        }
    }

    private var content: some View {
        // Thirteen, to match the finished message a streaming one turns into: there the gap between blocks
        // is ten plus the three of line spacing that follows a block's last line. At ten the bubble grew
        // a few points when the reply finished, which read as it settling.
        VStack(alignment: .leading, spacing: MessageRendering.blockSpacing + MessageRendering.lineSpacing) {
            let blocks = blocks
            // Blocks a streaming reply has finished with never change again, so they're told apart by
            // where they sit and skipped. Before, every block's text was built again for each revealed word.
            let finished = isStreaming ? StreamingMarkdown.finished : nil
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                // The newest words come in faint and fill in as more follow. Only the last block is
                // growing, so only it is drawn that way.
                let growing = isStreaming && index == blocks.count - 1
                MarkdownBlock(block: block, index: index, isStreaming: isStreaming, textSize: textSize, opensNames: fileBot != nil,
                              finished: finished.flatMap { index < $0.count ? $0.reply : nil })
                    .equatable()
                    .textRenderer(StreamEdge(settled: growing ? settled : 1))
            }
        }
        .font(.system(size: textSize))
        .foregroundStyle(Theme.primary)
        .lineSpacing(3)
    }
}

/// One block of a message. Its own view, so a block that hasn't changed isn't built again.
private struct MarkdownBlock: View, Equatable {
    let block: MarkdownDocument.Block
    let index: Int
    let isStreaming: Bool
    let textSize: Double
    /// Whether the screen knows whose files this text names. Where it doesn't, a name alone can't be
    /// found, so it's left as plain text and not drawn as a link that does nothing.
    let opensNames: Bool
    /// The streaming reply this block is a finished part of, if it is one.
    let finished: Int?

    nonisolated static func == (old: MarkdownBlock, new: MarkdownBlock) -> Bool {
        guard old.index == new.index, old.isStreaming == new.isStreaming, old.textSize == new.textSize,
              old.opensNames == new.opensNames else { return false }
        // A finished block of the same reply in the same place is the same block, without reading its text.
        if let reply = old.finished, reply == new.finished { return true }
        return old.finished == new.finished && old.block == new.block
    }

    private var icons: AppIconCache { AppIconCache.shared }

    var body: some View {
        switch block {
        case .paragraph(let text):
            inline(text)
        case .heading(let text):
            inline(text).fontWeight(.semibold)
        case .bullet(let text):
            listRow(marker: "•", text: text)
        case .numbered(let number, let text):
            listRow(marker: "\(number).", text: text)
        case .table(let header, let rows):
            table(header: header, rows: rows)
        case .code(let text):
            CodeBlock(code: text, showsCopy: !isStreaming)
        case .media(let items):
            MediaGallery(items: items)
        }
    }

    /// Each link gets its app's icon inline, so a list reads like the apps it points to.
    private func inline(_ parsed: AttributedString) -> Text {
        var result = Text("")
        for run in parsed.runs {
            var piece = AttributedString(parsed[run.range])
            if !opensNames, let link = run.link, let path = FileLinks.path(from: link), !FileLinks.isFull(path) { piece.link = nil }
            if let host = run.link?.host() {
                piece.underlineStyle = .single
                let tile = Text(Image(uiImage: icons.inlineTile(for: host))).baselineOffset(-3)
                result = Text("\(result)\(tile) \(Text(piece))")
            } else {
                result = Text("\(result)\(Text(piece))")
            }
        }
        return result
    }

    /// Scrolls sideways when wide, so columns keep a readable width on a phone.
    private func table(header: [AttributedString], rows: [[AttributedString]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        inline(cell).fontWeight(.semibold).frame(maxWidth: 220, alignment: .leading)
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider().overlay(Theme.hairline)
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            inline(cell).frame(maxWidth: 220, alignment: .leading)
                        }
                    }
                }
            }
            .font(.system(size: max(textSize - 2, 13)))
            .padding(12)
        }
        .background(Theme.codeFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func listRow(marker: String, text: AttributedString) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(marker).foregroundStyle(Theme.secondary).frame(minWidth: 14)
            inline(text)
        }
    }
}

/// A streaming reply, parsed without starting over for every revealed word. Everything before a blank line
/// is finished, so it's parsed once and kept, and only the part still growing is parsed each time.
/// Parsing the whole reply 30 times a second cost more the longer it got, all on the main thread.
@MainActor
enum StreamingMarkdown {
    /// The finished part of the reply, ending just before a blank line, and what it parsed to.
    private static var settled = ""
    private static var settledBlocks: [MarkdownDocument.Block] = []
    /// Counts replies, so a finished block of one is never taken for a block of the next.
    private static var reply = 0

    /// How many blocks at the start are finished and won't change, and which reply they belong to.
    /// Pictures at the end of the finished part aren't counted: the next ones to arrive join their grid.
    static var finished: (count: Int, reply: Int) {
        if case .media? = settledBlocks.last { return (settledBlocks.count - 1, reply) }
        return (settledBlocks.count, reply)
    }

    static func blocks(_ text: String) -> [MarkdownDocument.Block] {
        // A different reply, or one that was rewritten: start again.
        if !settled.isEmpty, !text.utf8.starts(with: settled.utf8) {
            settled = ""
            settledBlocks = []
            reply += 1
        }
        var rest = afterSettled(in: text)
        if let end = settledEnd(in: text, after: rest) {
            settledBlocks = MarkdownDocument.normalised(settledBlocks + MarkdownDocument(String(text[rest..<end]), autoLink: false).blocks)
            settled = String(text[..<end])
            rest = end
        }
        // Once more over the whole reply, so pictures either side of the join share a grid, as they will
        // when the reply is finished.
        return MarkdownDocument.normalised(settledBlocks + MarkdownDocument(tidied(String(text[rest...])), autoLink: false).blocks)
    }

    /// Where the finished part can now end, just after the line break that closes it. The parser starts
    /// afresh after a blank line, and also after a list item or a heading, which are whole in one line.
    /// A long list has no blank lines, so without the second rule all of it was parsed again for every word.
    private static func settledEnd(in text: String, after start: String.Index) -> String.Index? {
        var best: String.Index?
        if let gap = lastBlankLine(in: text, after: start), isClosed(text[start..<gap]) {
            best = text.utf8.index(gap, offsetBy: 2)
        }
        // The last line that has ended, if it stands alone.
        let from = best ?? start
        guard let lastBreak = text[from...].lastIndex(of: "\n") else { return best }
        let before = text[from..<lastBreak]
        let line = before[(before.lastIndex(of: "\n").map(before.index(after:)) ?? before.startIndex)...]
        guard standsAlone(line), isClosed(before) else { return best }
        return text.index(after: lastBreak)
    }

    /// A list item or a heading: one line, one block, whatever follows it. A bar could make it a table's
    /// header once the next line arrives, so that waits for a blank line.
    private static func standsAlone(_ line: Substring) -> Bool {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard !line.contains("|"), !line.hasSuffix("\r") else { return false }
        return line.hasPrefix("#") || line.hasPrefix("- ") || line.hasPrefix("* ") || line.firstMatch(of: /^\d+\.\s+.*$/) != nil
    }

    /// The part still being written, with half-typed marks kept out of sight. Without this a bold phrase
    /// showed its asterisks until the closing pair arrived, then jumped to bold, and a link showed its
    /// address until its last bracket.
    static func tidied(_ tail: String) -> String {
        // Inside an open code block everything is meant literally.
        guard tail.components(separatedBy: "```").count % 2 == 1 else { return tail }
        // A picture's tag or link still arriving stays out of sight, so its path never flashes up.
        var tail = MessageMedia.heldBack(tail)
        // A link whose address is still arriving reads as its words alone.
        if let open = tail.range(of: #"\[([^\]\n]*)\]\([^)\n]*$"#, options: .regularExpression) {
            let label = tail[open].dropFirst().prefix { $0 != "]" }
            tail.replaceSubrange(open, with: label)
        }
        for mark in ["**", "`"] where tail.components(separatedBy: mark).count % 2 == 0 {
            // Just opened, with nothing after it yet: leave the mark out. Otherwise close it for now.
            if tail.hasSuffix(mark) { tail.removeLast(mark.count) } else { tail += mark }
        }
        return tail
    }

    private static func afterSettled(in text: String) -> String.Index {
        text.utf8.index(text.startIndex, offsetBy: settled.utf8.count)
    }

    /// Where the last pair of newlines after `start` begins.
    private static func lastBlankLine(in text: String, after start: String.Index) -> String.Index? {
        let bytes = text.utf8
        var index = bytes.endIndex
        var newlineAfter = false
        while index > start {
            index = bytes.index(before: index)
            guard bytes[index] == 10 else {
                newlineAfter = false
                continue
            }
            // Not straight after a carriage return, which would split a Windows line ending in two.
            if newlineAfter, index > start, bytes[bytes.index(before: index)] != 13 { return index }
            newlineAfter = true
        }
        return nil
    }

    /// True when every code fence in the text is closed, so a blank line after it is a real break. A fence
    /// line with a bar in it could be read as part of a table, so that counts as not closed, to be safe.
    private static func isClosed(_ text: Substring) -> Bool {
        var fences = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("```") else { continue }
            if trimmed.contains("|") { return false }
            fences += 1
        }
        return fences % 2 == 0
    }
}

/// Code with a one-tap copy button in its corner.
private struct CodeBlock: View {
    let code: String
    var showsCopy = true
    @State private var copied = false

    var body: some View {
        // Long lines wrap, as in a finished message, and the copy button keeps a column of its own.
        Text(code)
            .font(.system(size: scaled(14), design: .monospaced))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, MessageRendering.codeButtonGutter)
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .background(Theme.codeFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if showsCopy {
                Button {
                    UIPasteboard.general.string = code
                    Haptics.tap()
                    withAnimation(.snappy) { copied = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        withAnimation(.snappy) { copied = false }
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: scaled(13), weight: .medium))
                        .foregroundStyle(copied ? Theme.primary : Theme.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 30, height: 30)
                        .background(Theme.surface.opacity(0.9), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(5)
                .accessibilityLabel(copied ? "Copied" : "Copy code")
            }
        }
    }
}

/// Draws the end of a growing piece of text faint, brightening over the last few letters, so new words
/// seem to fade in as the text moves on. Nothing is timed per word: a letter brightens because more
/// letters arrived after it. `settled` fills the faint end in when the words stop.
struct StreamEdge: TextRenderer {
    var settled: Double
    /// How many letters back from the end the fade reaches.
    private static let reach = 18.0
    private static let faintest = 0.08

    var animatableData: Double {
        get { settled }
        set { settled = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard settled < 1 else {
            for line in layout { context.draw(line) }
            return
        }
        let total = layout.reduce(0) { count, line in count + line.reduce(0) { $0 + $1.count } }
        var index = 0
        for line in layout {
            let length = line.reduce(0) { $0 + $1.count }
            // A line that ends before the fade starts is drawn whole, which is nearly all of them.
            if Double(total - (index + length)) >= Self.reach {
                context.draw(line)
                index += length
                continue
            }
            for run in line {
                for glyph in run {
                    let fromEnd = Double(total - index)
                    let spatial = Self.faintest + (1 - Self.faintest) * min(fromEnd / Self.reach, 1)
                    var faded = context
                    faded.opacity = spatial + (1 - spatial) * settled
                    faded.draw(glyph)
                    index += 1
                }
            }
        }
    }
}
