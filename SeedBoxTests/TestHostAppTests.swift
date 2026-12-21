import XCTest
@testable import SeedBox

/// Guards the user's data. If one of these fails, the tests may have opened the
/// user's library: stop running them until it is fixed.
@MainActor
final class TestHostAppTests: XCTestCase {
    func testTestsRunInTheEmptyHostApp() {
        XCTAssertTrue(TestHostApp.isHostingTests)
    }

    func testSharedViewModelHasNoAccessToTheUsersLibrary() {
        let viewModel = ModManagerViewModel.shared

        XCTAssertFalse(viewModel.state.hasSavedFolderAccess)
        XCTAssertTrue(
            viewModel.install.modSetDirectoryURL.path.hasPrefix(
                FileManager.default.temporaryDirectory.standardizedFileURL.path
            )
        )
    }
}
