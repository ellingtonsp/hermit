import Testing
@testable import Hermit

struct ConnectorSitesTests {
    @Test func aConnectorIsReadFromAToolsName() {
        #expect(ActivityIcon.connector(forTool: "mcp__wispr_flow__search_meetings") == "wispr_flow")
        #expect(ActivityIcon.connector(forTool: "web_search") == nil)
        #expect(ActivityIcon.connector(forTool: "mcp__notion") == nil)
        #expect(ConnectorSites.key("Wispr-Flow") == "wispr_flow")
    }

    /// The bridge's `page_site` gives the same answers, in `test_a_page_a_bot_opens_carries_its_site`.
    @Test func aPageABotOpensHasASite() {
        #expect(ActivityIcon.pageSite(forTool: "browser_navigate", detail: "{'url': 'https://Docs.Acme.example/pricing?x=1'}") == "docs.acme.example")
        #expect(ActivityIcon.pageSite(forTool: "web_extract", detail: #"{"urls": ["http://acme.example/a"]}"#) == "acme.example")
        #expect(ActivityIcon.pageSite(forTool: "web_search", detail: "{'query': 'https://acme.example'}") == nil)
        #expect(ActivityIcon.pageSite(forTool: "browser_navigate", detail: "{'url': 'http://127.0.0.1:8080'}") == nil)
        #expect(ActivityIcon.pageSite(forTool: "browser_snapshot", detail: "{}") == nil)
        #expect(ActivityIcon.pageSite(forTool: "terminal", detail: "curl https://acme.example") == nil)
    }

    /// The bridge's `site_host` gives the same answers, in `test_a_site_is_a_plain_host`.
    @Test func aSiteIsAPlainHost() {
        #expect(ConnectorSites.site(ofURL: "https://api.acme.example/v1") == "acme.example")
        #expect(ConnectorSites.site(ofURL: "https://mcp.example") == "mcp.example")
        for url in ["http://127.0.0.1:9000/mcp", "http://localhost:1/x", "", "notes --stdio"] {
            #expect(ConnectorSites.site(ofURL: url) == nil)
        }
        #expect(ConnectorSites.site(ofURL: nil) == nil)
    }
}
