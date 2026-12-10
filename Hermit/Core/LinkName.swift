import Foundation

/// What to call a link on a button, and whose icon goes beside it. "Open Docs" says more than
/// "Open docs.google.com".
enum LinkName {
    struct Found: Equatable {
        let name: String
        /// What `AppIconCache` knows the icon by: the site, or one of its marks for a kind of document.
        let icon: String
    }

    static func of(_ url: URL) -> Found {
        // Only a leading "www." goes, and the trailing dot a full address may end in.
        var host = (url.host() ?? "").lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let path = url.path().lowercased()
        if host == "docs.google.com" {
            for (start, name) in [("/document", "Docs"), ("/spreadsheets", "Sheets"), ("/presentation", "Slides"), ("/forms", "Forms")]
            where path.hasPrefix(start) {
                return Found(name: name, icon: host + start)
            }
            return Found(name: "Docs", icon: host)
        }
        // Named map sites only. Any host starting "maps." would have called "maps.evil.com" Maps.
        if ["maps.google.com", "maps.apple.com", "maps.app.goo.gl"].contains(host)
            || ["goo.gl", "google.com"].contains(host) && path.hasPrefix("/maps") {
            return Found(name: "Maps", icon: host)
        }
        // With the dot, so "notatlassian.net" isn't Jira.
        if host.hasSuffix(".atlassian.net") {
            return Found(name: path.hasPrefix("/wiki") ? "Confluence" : "Jira", icon: host)
        }
        let known = sites.first { host == $0.key || host.hasSuffix("." + $0.key) }
        return Found(name: known?.value ?? host, icon: host)
    }

    /// Sites a card is likely to link, by the end of their address.
    private static let sites: [String: String] = [
        "mail.google.com": "Gmail", "calendar.google.com": "Google Calendar", "meet.google.com": "Meet",
        "drive.google.com": "Drive", "notion.so": "Notion", "notion.com": "Notion", "notion.site": "Notion", "github.com": "GitHub",
        "linear.app": "Linear", "figma.com": "Figma", "slack.com": "Slack", "youtube.com": "YouTube",
        "youtu.be": "YouTube", "zoom.us": "Zoom", "linkedin.com": "LinkedIn", "x.com": "X", "twitter.com": "X",
        "amazon.com": "Amazon", "airbnb.com": "Airbnb", "booking.com": "Booking", "expedia.com": "Expedia",
        "canva.com": "Canva", "vercel.com": "Vercel", "stripe.com": "Stripe", "asana.com": "Asana",
        "dropbox.com": "Dropbox", "airtable.com": "Airtable", "trello.com": "Trello", "calendly.com": "Calendly",
        "docusign.com": "DocuSign", "docusign.net": "DocuSign", "loom.com": "Loom", "substack.com": "Substack",
        "medium.com": "Medium", "reddit.com": "Reddit", "wikipedia.org": "Wikipedia", "spotify.com": "Spotify",
        "music.apple.com": "Music", "podcasts.apple.com": "Podcasts", "apps.apple.com": "App Store",
        "instagram.com": "Instagram", "facebook.com": "Facebook", "intuit.com": "QuickBooks", "mercury.com": "Mercury",
        "hubspot.com": "HubSpot", "salesforce.com": "Salesforce", "yelp.com": "Yelp", "opentable.com": "OpenTable",
        "tripadvisor.com": "Tripadvisor", "united.com": "United", "delta.com": "Delta", "aa.com": "American",
        "southwest.com": "Southwest", "alaskaair.com": "Alaska",
    ]
}
