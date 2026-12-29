import Foundation
import Testing

struct AppHeaderTests {
    @Test func showsVersionAndBuildTime() {
        #expect(AppHeader.details(version: "1.2.3", built: date(2026, 12, 9, 14, 5)) == "Version 1.2.3 · Built 9 Dec 2026, 14:05")
    }

    @Test func leavesOutWhatItDoesNotKnow() {
        #expect(AppHeader.details(version: "1.2.3", built: nil) == "Version 1.2.3")
        #expect(AppHeader.details(version: nil, built: nil) == "")
    }
}
