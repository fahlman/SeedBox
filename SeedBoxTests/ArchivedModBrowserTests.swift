import XCTest
@testable import SeedBox

final class ArchivedModBrowserTests: XCTestCase {
    func testFiltersArchivedModsBySearchTextAndReason() {
        let deleted = makeArchivedMod(
            name: "Content Patcher",
            author: "Pathoschild",
            version: "1.0.0",
            folderName: "ContentPatcher",
            reason: .deleted
        )
        let updated = makeArchivedMod(
            name: "Farm Expansion",
            author: "Example Author",
            version: "2.0.0",
            folderName: "FarmExpansion",
            reason: .updated
        )
        let archivedMods = [deleted, updated]

        XCTAssertEqual(
            ArchivedModBrowser(searchText: "pathos 1.0", reasonFilter: .deleted)
                .visibleMods(in: archivedMods)
                .map(\.folderName),
            ["ContentPatcher"]
        )
        XCTAssertEqual(
            ArchivedModBrowser(searchText: "farm", reasonFilter: .all)
                .visibleMods(in: archivedMods)
                .map(\.folderName),
            ["FarmExpansion"]
        )
        XCTAssertTrue(
            ArchivedModBrowser(searchText: "content", reasonFilter: .updated)
                .visibleMods(in: archivedMods)
                .isEmpty
        )
    }

    func testSelectionLeavesOutModsThatAreNotShown() {
        let archivedMods = ["Alpha", "Bravo"].map { name in
            makeArchivedMod(
                name: name,
                author: "Example Author",
                version: "1.0.0",
                folderName: name,
                reason: .deleted
            )
        }
        var browser = ArchivedModBrowser(selectedArchiveIDs: Set(archivedMods.map(\.id)))
        XCTAssertEqual(browser.selectedMods(in: archivedMods), archivedMods)

        browser.searchText = "bravo"

        XCTAssertEqual(browser.selectedMods(in: archivedMods).map(\.folderName), ["Bravo"])
    }

    private func makeArchivedMod(
        name: String,
        author: String,
        version: String,
        folderName: String,
        reason: ModArchiveReason
    ) -> ArchivedModInfo {
        let containerURL = URL(fileURLWithPath: "/tmp/archive/\(folderName)", isDirectory: true)
        return ArchivedModInfo(
            url: containerURL.appendingPathComponent(folderName, isDirectory: true),
            containerURL: containerURL,
            folderName: folderName,
            reason: reason,
            archivedDate: Date(timeIntervalSince1970: 1_750_000_000),
            manifest: ModManifest(
                name: name,
                author: author,
                version: version,
                description: nil,
                uniqueID: "Test.\(folderName)",
                entryDll: nil,
                minimumApiVersion: nil,
                updateKeys: nil,
                contentPackFor: nil,
                dependencies: nil
            )
        )
    }
}
