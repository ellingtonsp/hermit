import Testing
@testable import Hermit

struct ConnectorSitesTests {
    @Test func aConnectorIsReadFromAToolsName() {
        #expect(ActivityIcon.connector(forTool: "mcp__wispr_flow__search_meetings") == "wispr_flow")
        #expect(ActivityIcon.connector(forTool: "web_search") == nil)
        #expect(ActivityIcon.connector(forTool: "mcp__notion") == nil)
        #expect(ConnectorSites.key("Wispr-Flow") == "wispr_flow")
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
