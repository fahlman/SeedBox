import XCTest
@testable import SeedBox

final class SourceSnapshotTests: SeedBoxTestCase {
    func testAnUnchangedFolderMatches() throws {
        let folderURL = try makeFolder()
        let snapshot = try XCTUnwrap(SourceSnapshot(url: folderURL))

        XCTAssertTrue(snapshot.matchesItem(at: folderURL))
        // Finder adds this when someone looks inside.
        try Data().write(to: folderURL.appendingPathComponent(".DS_Store"))
        XCTAssertTrue(snapshot.matchesItem(at: folderURL))
    }

    func testAnyOtherChangeInAFolderShows() throws {
        let changes: [(URL) throws -> Void] = [
            { try Data("new".utf8).write(to: $0.appendingPathComponent("Mod/new.txt")) },
            { try Data("other".utf8).write(to: $0.appendingPathComponent("Mod/notes.txt")) },
            { try FileManager.default.removeItem(at: $0.appendingPathComponent("Mod/notes.txt")) },
            {
                try FileManager.default.createDirectory(
                    at: $0.appendingPathComponent("Empty"),
                    withIntermediateDirectories: false
                )
            },
            {
                try FileManager.default.createSymbolicLink(
                    at: $0.appendingPathComponent("Link"),
                    withDestinationURL: $0.appendingPathComponent("Mod")
                )
            }
        ]
        for (index, change) in changes.enumerated() {
            let folderURL = try makeFolder(named: "Folder \(index)")
            let snapshot = try XCTUnwrap(SourceSnapshot(url: folderURL))
            try change(folderURL)
            XCTAssertFalse(snapshot.matchesItem(at: folderURL), "Change \(index)")
        }
    }

    func testAnotherFileWithTheSameNameAndContentsShows() throws {
        let fileURL = temporaryDirectory.appendingPathComponent("Mod.zip")
        try Data("download".utf8).write(to: fileURL)
        let snapshot = try XCTUnwrap(SourceSnapshot(url: fileURL))
        XCTAssertTrue(snapshot.matchesItem(at: fileURL))

        // The first file stays, so the second one can't get its number on the disk.
        try FileManager.default.moveItem(
            at: fileURL,
            to: temporaryDirectory.appendingPathComponent("Old.zip")
        )
        XCTAssertFalse(snapshot.matchesItem(at: fileURL))
        try Data("download".utf8).write(to: fileURL)
        XCTAssertFalse(snapshot.matchesItem(at: fileURL))
    }

    private func makeFolder(named name: String = "Folder") throws -> URL {
        let folderURL = temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        let modURL = try makeModPackage(name: "Mod", in: folderURL)
        try Data("notes".utf8).write(to: modURL.appendingPathComponent("notes.txt"))
        return folderURL
    }
}
