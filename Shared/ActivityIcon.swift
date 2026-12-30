import Foundation

/// A small SF Symbol for what a bot is doing, shown beside the activity line, on the Live Activity
/// and in the Dynamic Island. The bridge has the same table (`LIVE_ICONS`), so keep them in step.
enum ActivityIcon {
    static let thinking = "brain"
    static let teammate = "person.2"
    static let needs = "hand.raised.fill"
    static let done = "checkmark"
    static let stopping = "stop.circle"
    static let other = "gearshape"
    /// A connector whose own icon hasn't been fetched, or that has no site to fetch one from.
    static let connector = "puzzlepiece.extension"
    /// A step in a Live Activity's trail that is a connector's site, not a symbol: `app:notion.com`.
    static let appPrefix = "app:"

    /// The connector a step calls, as Hermes spells it in a tool's name: `mcp__<connector>__<tool>`.
    static func connector(forTool tool: String?) -> String? {
        let parts = (tool ?? "").lowercased().components(separatedBy: "__")
        return parts.count >= 3 && parts[0] == "mcp" && !parts[1].isEmpty ? parts[1] : nil
    }

    /// The site of the page a step opens or reads, from the address in what the tool was given. The bridge
    /// has the same rule (`page_site`).
    static func pageSite(forTool tool: String?, detail: String?) -> String? {
        guard isPageTool(tool), let host = detail?.firstMatch(of: /https?:\/\/([A-Za-z0-9.-]+)/)?.1 else { return nil }
        let site = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard site.wholeMatch(of: /[a-z0-9-]+(\.[a-z0-9-]+)+/) != nil, site.wholeMatch(of: /[0-9.]+/) == nil else { return nil }
        return site
    }

    static func isPageTool(_ tool: String?) -> Bool {
        let name = (tool ?? "").lowercased()
        return name.hasPrefix("browser_") || name.contains("web_extract")
    }

    /// Where a site's icon is kept once the app has fetched it, in the folder the Live Activity reads too.
    /// Every Google site shares one mark, as `AppIconCache` has it.
    static func iconFile(host: String) -> URL? {
        let kept = !host.contains("/") && (host == "google.com" || host.hasSuffix(".google.com")) ? "www.google.com" : host
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.group)?
            .appending(path: "icon-\(kept.replacingOccurrences(of: "/", with: "_"))")
    }

    /// First match wins, so the more specific names come first.
    static let table: [(keys: [String], symbol: String)] = [
        (["execute_code"], "chevron.left.forwardslash.chevron.right"),
        (["terminal", "process"], "terminal"),
        (["skill_view"], "graduationcap"),
        (["skill_manage"], "wand.and.stars"),
        (["delegate", "subagent"], "person.2.wave.2"),
        (["message_agent"], "person.2"),
        (["session_search"], "clock.arrow.circlepath"),
        (["memory"], "note.text"),
        (["hermes_card"], "rectangle.on.rectangle"),
        (["gmail", "mail", "inbox"], "envelope"),
        (["calendar", "event"], "calendar"),
        (["notion"], "doc.richtext"),
        (["slack"], "bubble.left.and.bubble.right"),
        (["linear", "github"], "checklist"),
        (["drive", "docs", "sheets", "slides"], "folder"),
        (["web_search", "web_extract", "x_search"], "magnifyingglass"),
        (["browser"], "safari"), (["hermit_phone"], "candybarphone"),
        (["image", "vision"], "photo"),
        (["read_file", "search_files", "write_file", "patch"], "doc.on.doc"),
        (["cronjob", "cron"], "clock"),
        (["send_message"], "paperplane"),
    ]

    static func symbol(forTool tool: String?) -> String {
        let name = (tool ?? "").lowercased()
        guard !name.isEmpty else { return thinking }
        return table.first { $0.keys.contains { name.contains($0) } }?.symbol ?? other
    }
}
