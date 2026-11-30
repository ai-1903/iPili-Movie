#if os(iOS)
import Testing
@testable import iPili

struct LibrarySpotlightTests {
    @Test func keywordsIncludeChineseFragmentsAuthorAndVideoID() {
        let entry = LibrarySpotlight.Entry(key: "local-download-id",
                                            title: "深海摄影・器材笔记", subtitle: "阿海",
                                            videoID: "BV123")
        #expect(entry.keywords.contains("海摄"))
        #expect(entry.keywords.contains("器材"))
        #expect(entry.keywords.contains("阿海"))
        #expect(entry.keywords.contains("BV123"))
        #expect(!entry.keywords.contains("影器"))
        #expect(!entry.keywords.contains("local-download-id"))
    }

    @Test func identifiersAreScopedToAccountAndCollection() {
        let first = LibrarySpotlightRoute(owner: 42, domain: "favorites-1", key: "BV123")
        let second = LibrarySpotlightRoute(owner: 42, domain: "favorites-2", key: "BV123")
        #expect(first.identifier != second.identifier)
        #expect(LibrarySpotlightRoute(identifier: first.identifier) == first)
        #expect(LibrarySpotlightRoute(identifier: "unrelated:42:downloads:123") == nil)
    }
}
#endif
