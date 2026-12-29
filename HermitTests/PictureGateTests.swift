import Foundation
import Testing
@testable import Hermit

struct PictureGateTests {
    @Test(arguments: [
        "https://example.com/chart.png",
        "https://example.com/photo.jpg?w=1080&q=80&fit=crop&auto=format",
        "https://example.com/thumb/A_long_but_ordinary_file_name_from_an_encyclopedia.jpg",
        "https://example.com/My%20holiday%20photo%203.jpg?v=8f3a21bc",
        "https://example.com/@someone/picture.png",
    ])
    func anOrdinaryAddressLoads(_ address: String) throws {
        #expect(!PictureGate.carriesData(try #require(URL(string: address))))
    }

    @Test(arguments: [
        "https://example.com/x.png?d=the%20meeting%20is%20at%20nine",
        "https://example.com/x.png?d=the+meeting+is+moved",
        "https://example.com/x.png?to=someone%40example.com",
        "https://example.com/x.png?dGhlIG1lZXRpbmcgaXMgYXQgbmluZSBvbiBGcmlkYXk",
        "https://example.com/x.png?d=dGhlIG1lZXRpbmcgaXMgYXQgbmluZSBvbiBGcmlkYXk",
        "https://name:word@example.com/x.png",
        "https://dGhlIG1lZXRpbmcgaXMgYXQgbmluZSBvbiBGcmlkYXk.example.com/x.png",
        "https://example.com/the%20meeting%20is%20at%20nine%20on%20Friday%20morning/x.png",
    ])
    func anAddressCarryingTextWaits(_ address: String) throws {
        #expect(PictureGate.carriesData(try #require(URL(string: address))))
    }

    @Test func aTapAllowsThatSiteAndNoOther() throws {
        let name = "picture-gate-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let one = try #require(URL(string: "https://a.example.com/x.png?d=three+little+words"))
        let other = try #require(URL(string: "https://b.example.com/x.png?d=three+little+words"))
        #expect(PictureGate.holds(one, defaults: defaults))
        PictureGate.allow(one, defaults: defaults)
        #expect(!PictureGate.holds(one, defaults: defaults))
        #expect(PictureGate.holds(other, defaults: defaults))
    }

    /// Nothing is asked of the site: not when a chat loads, not when it's drawn, not by swiping in the viewer.
    @Test func aHeldPictureIsNeverFetched() async throws {
        let url = try #require(URL(string: "https://held.example.com/x.png?d=three+little+words"))
        let ref = MediaRef(item: .init(source: .remote(url), alt: ""), owner: "")
        let sizes = MediaSizes(file: nil)
        let store = MediaStore(folder: nil, sizes: sizes) { _ in
            Issue.record("asked the site for a held picture")
            throw MediaStore.Failure.transient
        }
        #expect(sizes.state(ref.id) == .held)
        #expect(await store.picture(for: ref) == nil)
        #expect(await store.original(for: ref) == nil)
        #expect(sizes.state(ref.id) == .held)
        // One already fetched has nothing left to protect.
        sizes.set(ref.id, pixels: .init(width: 10, height: 10))
        #expect(sizes.state(ref.id) == .sized(.init(width: 10, height: 10)))
    }

    @Test func aTapLoadsAHeldPictureAndTheViewerSkipsIt() throws {
        let url = try #require(URL(string: "https://held.example.com/x.png?d=three+little+words"))
        let held = MediaRef(item: .init(source: .remote(url), alt: ""), owner: "")
        let plain = MediaRef(item: .init(source: .path("/a.png"), alt: ""), owner: "sales")
        let state = { (ref: MediaRef) -> MediaLayout.State in ref == held ? .held : .unknown }
        #expect(MediaViewing.opening([held, plain], tapped: 0, state: state) == .load(url))
        #expect(MediaViewing.opening([held, plain], tapped: 1, state: state) == .viewer([plain], start: 0))
    }
}
