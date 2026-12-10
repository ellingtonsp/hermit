import Foundation
import Testing
@testable import Hermit

@Suite struct LinkNameTests {
    @Test(arguments: [
        ("https://docs.google.com/document/d/abc/edit", "Docs", "docs.google.com/document"),
        ("https://docs.google.com/spreadsheets/d/abc/edit", "Sheets", "docs.google.com/spreadsheets"),
        ("https://docs.google.com/presentation/d/abc", "Slides", "docs.google.com/presentation"),
        ("https://docs.google.com/drawings/d/abc", "Docs", "docs.google.com"),
        ("https://www.notion.so/page", "Notion", "notion.so"),
        ("https://app.notion.com/p/abc", "Notion", "app.notion.com"),
        ("https://acme.atlassian.net/wiki/x", "Confluence", "acme.atlassian.net"),
        ("https://acme.atlassian.net/browse/X-1", "Jira", "acme.atlassian.net"),
        ("https://www.google.com/maps/place/x", "Maps", "google.com"),
        ("https://maps.apple.com/?q=x", "Maps", "maps.apple.com"),
        ("https://maps.app.goo.gl/abc", "Maps", "maps.app.goo.gl"),
        ("https://www.example.com/read", "example.com", "example.com"),
        // Case, ports and a trailing dot don't change what a site is.
        ("https://GitHub.com/owner/repo", "GitHub", "github.com"),
        ("https://github.com:443/owner/repo", "GitHub", "github.com"),
        ("https://github.com./owner/repo", "GitHub", "github.com"),
        ("https://gist.github.com/x", "GitHub", "gist.github.com"),
    ])
    func aLinkIsCalledByWhatItOpens(link: String, name: String, icon: String) {
        #expect(LinkName.of(URL(string: link)!) == LinkName.Found(name: name, icon: icon))
    }

    /// A site's name only goes to that site: a look-alike keeps its own address as its name.
    @Test(arguments: [
        ("https://notion.so.evil.com/x", "notion.so.evil.com"),
        ("https://evilnotion.so/x", "evilnotion.so"),
        ("https://maps.evil.com/x", "maps.evil.com"),
        ("https://maps.google.com.evil.com/x", "maps.google.com.evil.com"),
        ("https://notatlassian.net/wiki", "notatlassian.net"),
        ("https://awww.example.com/x", "awww.example.com"),
        ("https://evil.com/maps", "evil.com"),
    ])
    func aLookAlikeIsNotNamedForTheSiteItCopies(link: String, name: String) {
        #expect(LinkName.of(URL(string: link)!).name == name)
    }
}
