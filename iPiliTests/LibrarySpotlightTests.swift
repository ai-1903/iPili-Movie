#if os(iOS)
import Testing
@testable import iPili

struct LibrarySpotlightTests {
    @Test func identifiersAreScopedToAccountAndCollection() {
        let first = LibrarySpotlightRoute(owner: 42, domain: "favorites-1", key: "BV123")
        let second = LibrarySpotlightRoute(owner: 42, domain: "favorites-2", key: "BV123")
        #expect(first.identifier != second.identifier)
        #expect(LibrarySpotlightRoute(identifier: first.identifier) == first)
        #expect(LibrarySpotlightRoute(identifier: "unrelated:42:downloads:123") == nil)
    }
}
#endif
