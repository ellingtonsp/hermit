import XCTest
@testable import Hermit

final class PageCacheTests: XCTestCase {
    override func tearDown() { PageCache.clear() }

    func testKeepsTheLastPageAndClears() throws {
        let json = Data(#"{"projects": [], "areas": []}"#.utf8)
        let list = try JSONDecoder().decode(ProjectList.self, from: json)
        XCTAssertNil(PageCache.value(PageCache.projects) as ProjectList?)
        PageCache.save(list, data: json, key: PageCache.projects)
        XCTAssertNotNil(PageCache.value(PageCache.projects) as ProjectList?)
        PageCache.clear()
        XCTAssertNil(PageCache.value(PageCache.projects) as ProjectList?)
    }

    func testAreaAndProjectKeysIgnoreCase() {
        XCTAssertEqual(PageCache.area("Sales"), PageCache.area("sales"))
        XCTAssertNotEqual(PageCache.area("Sales"), PageCache.subject("Sales"))
    }
}
