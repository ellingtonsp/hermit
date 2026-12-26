import CoreGraphics
import Testing
@testable import Hermit

struct BrowserTileTests {
    private let area = CGRect(x: 12, y: 100, width: 370, height: 600)

    private func tab(_ id: String, _ url: String, opener: String? = nil) -> BrowserTab {
        BrowserTab(id: id, title: "", url: url, opener: opener)
    }

    @Test func aWidePageMakesAWideTileAndATallOneANarrowerOne() {
        let wide = BrowserTile.size(picture: CGSize(width: 1280, height: 800), in: CGSize(width: 393, height: 852))
        #expect(wide.width > wide.height)
        #expect(wide.width <= 190)
        let tall = BrowserTile.size(picture: CGSize(width: 780, height: 1500), in: CGSize(width: 393, height: 852))
        #expect(tall.width < wide.width)
        // A very long page is held to a phone's shape, not shown as a strip.
        #expect(tall.height <= tall.width * 1.5 + 1)
        let unknown = BrowserTile.size(picture: .zero, in: CGSize(width: 393, height: 852))
        #expect(unknown.width > 0 && unknown.height > 0)
        #expect(BrowserTile.size(picture: CGSize(width: 1280, height: 800), in: CGSize(width: 1100, height: 800)).width == 280)
    }

    @Test func eachCornerSitsInsideTheArea() {
        let size = CGSize(width: 190, height: 120)
        for corner in BrowserTile.Corner.allCases {
            let frame = CGRect(origin: BrowserTile.origin(corner, size: size, in: area), size: size)
            #expect(area.contains(frame))
        }
        #expect(BrowserTile.origin(.bottomTrailing, size: size, in: area) == CGPoint(x: 192, y: 580))
    }

    @Test func aLetGoTileSettlesInTheNearestCornerOrWhereAFlickCarriesIt() {
        #expect(BrowserTile.corner(from: CGPoint(x: 60, y: 150), velocity: .zero, in: area) == .topLeading)
        #expect(BrowserTile.corner(from: CGPoint(x: 300, y: 650), velocity: .zero, in: area) == .bottomTrailing)
        // Let go near the top right, but thrown down and left.
        #expect(BrowserTile.corner(from: CGPoint(x: 300, y: 150), velocity: CGPoint(x: -1500, y: 2500), in: area) == .bottomLeading)
    }

    @Test func theTabOnTheAddressTheBotNamedIsPicked() {
        let tabs = [tab("a", "https://mail.example.com/inbox"), tab("b", "https://shop.example.com/cart"),
                    tab("c", "https://shop.example.com/checkout")]
        #expect(BrowserTile.pick(tabs: tabs, before: [], hint: #"{"url": "https://shop.example.com/checkout"}"#) == "c")
        #expect(BrowserTile.pick(tabs: tabs, before: [], hint: "https://shop.example.com/other") == "b")
        #expect(BrowserTile.pick(tabs: tabs, before: [], hint: "clicking the button") == nil)
        #expect(BrowserTile.pick(tabs: tabs, before: [], hint: nil) == nil)
    }

    @Test func otherwiseANewTabThenOneThatMoved() {
        let before = [tab("a", "https://mail.example.com/inbox"), tab("b", "https://shop.example.com/cart")]
        #expect(BrowserTile.pick(tabs: before + [tab("n", "about:blank")], before: before, hint: nil) == "n")
        let moved = [tab("a", "https://mail.example.com/inbox"), tab("b", "https://shop.example.com/paid")]
        #expect(BrowserTile.pick(tabs: moved, before: before, hint: nil) == "b")
        #expect(BrowserTile.pick(tabs: before, before: before, hint: nil) == nil)
    }

    @Test func theTabABotsOwnSessionNamedComesFirst() {
        var theirs = tab("b", "https://shop.example.com/cart")
        theirs.bot = "sales"
        let tabs = [tab("a", "https://mail.example.com/inbox"), theirs, tab("c", "https://news.example.com/")]
        #expect(BrowserTile.pick(tabs: tabs, before: [], hint: "https://news.example.com/", bot: "sales") == "b")
        // Another bot's tab says nothing about this one.
        #expect(BrowserTile.pick(tabs: tabs, before: [], hint: "https://news.example.com/", bot: "ops") == "c")
    }

    @Test func aPageUpByHandGoesWithTheMessageAndStaysOutOfTheChat() throws {
        let note = try #require(BrowserTile.pageNote(tab: "9AA520A6C9BCE92E139EF88F0BA5858F", url: "https://shop.example.com/cart?id=4"))
        #expect(note.contains("https://shop.example.com/cart?id=4 in tab 9AA520A6C9BCE92E139EF88F0BA5858F"))
        #expect(note.contains(#"switch_tab("9AA520A6C9BCE92E139EF88F0BA5858F")"#))
        let sent = "Add two more of these\n\n" + note
        #expect(ChatModel.split(sent).text == "Add two more of these")
        #expect(BrowserTile.notedSite(sent) == "On shop.example.com")
        #expect(BrowserTile.notedSite("Add two more of these") == nil)
    }

    @Test func onlyAWebPageAndARealTabAreNoted() {
        #expect(BrowserTile.pageNote(tab: "9AA520A6C9BC", url: "chrome://settings") == nil)
        #expect(BrowserTile.pageNote(tab: "9AA520A6C9BC", url: "about:blank") == nil)
        #expect(BrowserTile.pageNote(tab: "x\") or", url: "https://example.com") == nil)
        // An address can't close the note or start a line of its own.
        let note = BrowserTile.pageNote(tab: "9AA520A6C9BC", url: "https://example.com/a]%0A[b") ?? ""
        #expect(!note.dropFirst().dropLast().contains("]"))
        #expect(note.split(separator: "\n").count == 1)
        #expect((BrowserTile.pageNote(tab: "9AA520A6C9BC", url: "https://example.com/" + String(repeating: "a", count: 900)) ?? "").count < 520)
    }

    @Test func theLabelIsThePagesSite() {
        #expect(BrowserTile.label(for: "https://www.example.com/a/b?c") == "example.com")
        #expect(BrowserTile.label(for: "https://mail.example.com") == "mail.example.com")
        #expect(BrowserTile.label(for: "about:blank") == "Bot browser")
    }

    @Test func aSavedLoginSaysWhoseItIsAndWhereItsKept() {
        #expect(SavedLogin(id: "op:1", label: "Acme", username: "ada@example.com", source: "1Password").detail == "ada@example.com · 1Password")
        #expect(SavedLogin(id: "op:1", label: "Acme", username: "", source: "1Password").detail == "1Password")
        #expect(SavedLogin(id: "op:1", label: "Acme").detail == "")
    }

    @Test func aBotsVaultIsSummedUpInOneLine() {
        #expect(VaultBot(profile: "sales", sources: ["1Password"], vaults: ["Bots"], logins: 12).summary == "12 logins in Bots")
        #expect(VaultBot(profile: "sales", sources: ["Bitwarden"], logins: 1).summary == "1 login in Bitwarden")
        #expect(VaultBot(profile: "sales", locked: ["1Password"]).summary == "1Password isn't open to this bot")
        #expect(VaultBot(profile: "sales").summary == "No password manager")
        #expect(VaultBot(profile: "sales", failed: true).summary == "Couldn't be read")
    }
}
