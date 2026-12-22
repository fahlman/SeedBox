import XCTest
@testable import SeedBox

final class AuditLogStoreTests: SeedBoxTestCase {
    func testAppendReturnsTheExactPersistedRepresentation() throws {
        let logURL = temporaryDirectory.appendingPathComponent("Audit Log.plist")
        var originalEntry = entry(0)
        originalEntry.timestamp = Date(timeIntervalSince1970: 123.75)

        let recentEntries = try AuditLogStore.append(originalEntry, to: logURL)
        let persistedEntries = try AuditLogStore.loadEntries(from: logURL)

        XCTAssertEqual(recentEntries, persistedEntries)
        XCTAssertEqual(recentEntries.first?.timestamp.timeIntervalSince1970, 123)
    }

    func testAppendReturnsAndBoundsPersistedHistory() throws {
        let logURL = temporaryDirectory.appendingPathComponent("Audit Log.plist")
        var entries: [AuditLogEntry] = []

        for index in 0..<(AuditLogStore.recentEntryLimit + 3) {
            entries = try AuditLogStore.append(
                entry(index),
                to: logURL,
                retentionLimit: AuditLogStore.recentEntryLimit + 1
            )
            XCTAssertEqual(entries.last?.summary, "Entry \(index)")
        }

        let persistedEntries = try AuditLogStore.loadEntries(from: logURL)
        XCTAssertEqual(entries, persistedEntries)
        XCTAssertEqual(
            persistedEntries.count,
            AuditLogStore.recentEntryLimit + 1
        )
        XCTAssertEqual(persistedEntries.first?.summary, "Entry 2")
        XCTAssertEqual(persistedEntries.last?.summary, "Entry 102")
    }

    func testActivityShowsOnlyTheNewestEntries() {
        let auditTrail = AuditTrailState(
            logPath: "",
            entries: (0..<(AuditLogStore.recentEntryLimit + 3)).map(entry),
            lastErrorMessage: nil
        )

        XCTAssertEqual(auditTrail.recentEntries.count, AuditLogStore.recentEntryLimit)
        XCTAssertEqual(auditTrail.recentEntries.first?.summary, "Entry 3")
        XCTAssertEqual(auditTrail.recentEntries.last?.summary, "Entry 102")
    }

    func testUnknownEntryStaysInTheFileWithoutHidingOrBlockingOthers() throws {
        let logURL = temporaryDirectory.appendingPathComponent("Audit Log.plist")
        try AuditLogStore.append(entry(0), to: logURL)
        var newerEntry = try XCTUnwrap(storedEntries(at: logURL).first)
        newerEntry["action"] = "actionFromANewerVersion"
        newerEntry["count"] = 3
        newerEntry["isAutomatic"] = true
        newerEntry["subjects"] = [["kind": "newKind", "name": "Example"]]
        try writeStoredEntries(storedEntries(at: logURL) + [newerEntry], to: logURL)

        let recentEntries = try AuditLogStore.append(entry(1), to: logURL)

        XCTAssertEqual(recentEntries.map(\.summary), ["Entry 0", "Entry 1"])
        XCTAssertEqual(try AuditLogStore.loadEntries(from: logURL), recentEntries)
        let finalEntries = try storedEntries(at: logURL)
        XCTAssertEqual(finalEntries.count, 3)
        XCTAssertEqual(finalEntries[1] as NSDictionary, newerEntry as NSDictionary)
    }

    func testDamagedLogIsKeptAndRecordingStartsAgain() throws {
        let logURL = temporaryDirectory.appendingPathComponent("Audit Log.plist")
        let damagedData = Data("not a property list".utf8)
        try damagedData.write(to: logURL)
        XCTAssertThrowsError(try AuditLogStore.loadEntries(from: logURL))

        let recentEntries = try AuditLogStore.append(entry(0), to: logURL)

        XCTAssertEqual(recentEntries.map(\.summary), ["Entry 0"])
        XCTAssertEqual(try AuditLogStore.loadEntries(from: logURL), recentEntries)
        XCTAssertEqual(try recoveredFiles().map { try Data(contentsOf: $0) }, [damagedData])
    }

    func testLogThatCannotBeOpenedIsLeftInPlace() throws {
        let logURL = temporaryDirectory.appendingPathComponent("Audit Log.plist")
        try AuditLogStore.append(entry(0), to: logURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: logURL.path)

        XCTAssertThrowsError(try AuditLogStore.append(entry(1), to: logURL))

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: logURL.path)
        XCTAssertEqual(try AuditLogStore.loadEntries(from: logURL).map(\.summary), ["Entry 0"])
        XCTAssertEqual(try recoveredFiles(), [])
    }

    private func storedEntries(at logURL: URL) throws -> [[String: Any]] {
        let storedLog = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: logURL),
            format: nil
        )
        return try XCTUnwrap((storedLog as? [String: Any])?["entries"] as? [[String: Any]])
    }

    private func writeStoredEntries(_ entries: [[String: Any]], to logURL: URL) throws {
        try PropertyListSerialization.data(
            fromPropertyList: ["entries": entries],
            format: .xml,
            options: 0
        )
        .write(to: logURL)
    }

    private func recoveredFiles() throws -> [URL] {
        let recoveryDirectory = temporaryDirectory
            .appendingPathComponent(RecoveredData.folderName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: recoveryDirectory.path) else {
            return []
        }
        return try FileManager.default.contentsOfDirectory(
            at: recoveryDirectory,
            includingPropertiesForKeys: nil
        )
    }

    private func entry(_ index: Int) -> AuditLogEntry {
        AuditLogEntry(
            action: .modEnabled,
            summary: "Entry \(index)",
            modsDirectoryPath: "/tmp/Mods",
            selectedModSetID: ModSetStore.defaultSetID,
            selectedModSetName: AppStrings.ModSetNames.defaultSet,
            appliedModSetID: ModSetStore.defaultSetID
        )
    }
}
