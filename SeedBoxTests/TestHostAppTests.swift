import Security
import XCTest
@testable import SeedBox

/// Guards the user's data. If one of these fails, stop running the tests until
/// it is fixed: they may be reaching the user's own files.
@MainActor
final class TestHostAppTests: SeedBoxTestCase {
    func testTheTestHostIsTheAppThatStarted() {
        XCTAssertTrue(TestHostApp.hasStarted)
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.fahlsing.SeedBox.TestHost")
    }

    func testTestHostIsSandboxedWithoutTheNetworkOrTheUsersFiles() throws {
        let task = try XCTUnwrap(SecTaskCreateFromSelf(nil))
        func entitlement(_ name: String) -> Any? {
            SecTaskCopyValueForEntitlement(task, name as CFString, nil)
        }

        XCTAssertEqual(entitlement("com.apple.security.app-sandbox") as? Bool, true)
        for name in [
            "com.apple.security.application-groups",
            "com.apple.security.files.user-selected.read-only",
            "com.apple.security.files.user-selected.read-write",
            "com.apple.security.network.client",
            "com.apple.security.network.server",
            "com.apple.security.temporary-exception.files.absolute-path.read-write",
            "com.apple.security.temporary-exception.files.home-relative-path.read-write"
        ] {
            XCTAssertNil(entitlement(name), name)
        }
    }

    func testTestHostClaimsNoFileTypes() {
        for key in ["CFBundleDocumentTypes", "UTExportedTypeDeclarations"] {
            XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: key), key)
        }
    }

    func testSharedViewModelUsesOnlyTheTestHostsFolders() {
        guard TestHostApp.hasStarted else {
            return XCTFail("Another app is hosting the tests, so its shared view model isn't safe to use.")
        }

        let viewModel = ModManagerViewModel.shared
        let install = viewModel.install

        XCTAssertFalse(viewModel.state.hasSavedFolderAccess)
        assertSameFileURL(install.temporaryDirectory, TestHostApp.directory)
        for url in [
            install.modDirectoryURL,
            install.modSetDirectoryURL,
            install.archivedModsDirectoryURL,
            install.fileTransactionDirectoryURL,
            install.auditLogURL
        ] {
            assertIsInside(url, TestHostApp.directory)
        }
    }

    func testTestHostRefusesTheTrashTheNetworkAndNotifications() async throws {
        let install = try makeInstall()
        try makeInstalledMod(name: "Content Patcher", in: install)
        let sourceURL = try makeModPackage(name: "New Mod", in: makeDownloadsDirectory())
        let monitor = SpyModsFolderMonitor()
        let services = RefusingServices()
        let viewModel = TestHostApp.makeViewModel(
            in: temporaryDirectory,
            defaults: try makeIsolatedUserDefaults(),
            modsFolderMonitor: monitor,
            services: services
        )

        // The Trash needs no saved Mods folder, so check it before choosing one.
        let candidate = SourceCleanupCandidate(
            url: sourceURL,
            identity: try XCTUnwrap(SourceFileIdentity(url: sourceURL))
        )
        await viewModel.moveSourceFilesToTrash(
            for: SourceCleanupOffer(candidates: [candidate], importSummary: "")
        )
        XCTAssertEqual(services.refusedRequests, [.moveToTrash(sourceURL)])
        XCTAssertTrue(FileManager.default.directoryExists(at: sourceURL))

        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)
        await viewModel.checkForModUpdates()
        XCTAssertEqual(services.refusedRequests.last, .checkForUpdates)

        try makeInstalledMod(name: "Save Backup", in: install)
        monitor.simulateChange()
        try await waitUntil {
            services.refusedRequests.last == .notifyModsFolderChanged
        }
        XCTAssertEqual(services.refusedRequests.count, 3)
    }
}
