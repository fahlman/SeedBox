import XCTest
@testable import SeedBox

@MainActor
final class TestHostAppTests: XCTestCase {
    /// Guards the user's data. If this fails, the real app is hosting the tests
    /// and has already opened the user's library: stop running them until it is
    /// fixed.
    func testTestsRunInTheEmptyHostApp() {
        XCTAssertTrue(TestHostApp.isHostingTests)
    }
}
