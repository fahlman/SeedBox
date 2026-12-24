import XCTest
@testable import SeedBox

@MainActor
final class ModUpdateCheckTests: SeedBoxTestCase {
    func testClientUsesCurrentSMAPIUpdateRoute() {
        XCTAssertEqual(
            SMAPIModUpdateClient.endpoint.absoluteString,
            "https://smapi.io/api/v3.0/mods"
        )
    }

    func testRequestLeavesOutVersionsTheServiceCannotRead() throws {
        let body = try SMAPIModUpdateClient.requestBody(
            for: [
                ModUpdateQuery(uniqueID: "Test.Good", installedVersion: " 1.2.3-beta.4 ", updateKeys: []),
                ModUpdateQuery(uniqueID: "Test.Bad", installedVersion: "not a version", updateKeys: [])
            ],
            apiVersion: "unknown"
        )
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let mods = try XCTUnwrap(request["mods"] as? [[String: Any]])

        XCTAssertEqual(mods.map { $0["id"] as? String }, ["Test.Good", "Test.Bad"])
        XCTAssertEqual(mods.map { $0["installedVersion"] as? String }, ["1.2.3-beta.4", nil])
        XCTAssertEqual(request["apiVersion"] as? String, SMAPIModUpdateClient.fallbackAPIVersion)
    }

    func testKnowsWhichVersionsTheServiceCanRead() {
        for version in ["1.0", "0.1.0", "1.0.0-unofficial.1-author", "1.0.0-beta.2+build.5"] {
            XCTAssertEqual(SMAPIModUpdateClient.readableVersion(version), version)
        }
        for version in ["", "1", "v1.0.0", "1.0.01", "1.0.0-", "1.0.0-beta..2", "1.0.0 beta", "1.2.3.4", "0.0.0", "3000000000.0"] {
            XCTAssertNil(SMAPIModUpdateClient.readableVersion(version), version)
        }
        XCTAssertNil(SMAPIModUpdateClient.readableVersion(nil))
    }

    func testClientRejectsResponseWhoseDeclaredSizeExceedsLimit() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OversizedResponseURLProtocol.self]
        let client = SMAPIModUpdateClient(
            session: URLSession(configuration: configuration),
            maximumResponseByteCount: 16
        )

        do {
            _ = try await client.checkForUpdates(
                [
                    ModUpdateQuery(
                        uniqueID: "Example.Mod",
                        installedVersion: "1.0.0",
                        updateKeys: []
                    )
                ],
                apiVersion: "4.0.0"
            )
            XCTFail("An oversized response should be rejected.")
        } catch {
            XCTAssertEqual(
                error as? ModUpdateCheckError,
                .responseTooLarge(maximumByteCount: 16)
            )
        }
    }

    func testClientStopsUndeclaredResponseAtLimit() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [
            UndeclaredOversizedResponseURLProtocol.self
        ]
        let client = SMAPIModUpdateClient(
            session: URLSession(configuration: configuration),
            maximumResponseByteCount: 16
        )

        do {
            _ = try await client.checkForUpdates(
                [
                    ModUpdateQuery(
                        uniqueID: "Example.Mod",
                        installedVersion: "1.0.0",
                        updateKeys: []
                    )
                ],
                apiVersion: "4.0.0"
            )
            XCTFail("A streamed response should stop at the byte limit.")
        } catch {
            XCTAssertEqual(
                error as? ModUpdateCheckError,
                .responseTooLarge(maximumByteCount: 16)
            )
        }
    }

    func testUpdateChecksDefaultToEnabled() throws {
        let defaults = try makeIsolatedUserDefaults()

        XCTAssertTrue(ModManagerPreferences(defaults: defaults).checksForModUpdates)
    }

    func testCheckFindsUpdatesAndAuditsResult() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Test.ContentPatcher",
                suggestedVersion: "2.0.0",
                downloadURL: URL(string: "https://www.nexusmods.com/stardewvalley/mods/1915")
            ),
            ModUpdateCheckResult(
                uniqueID: "Test.CJBCheats",
                suggestedVersion: "3.1.0",
                downloadURL: nil
            )
        ])

        for modName in ["Content Patcher", "CJB Cheats"] {
            let modURL = install.modDirectoryURL
                .appendingPathComponent(modName.replacingOccurrences(of: " ", with: ""))
            try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
            try writeManifest(name: modName, to: modURL, version: "1.2.3")
        }

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertEqual(checker.receivedQueries.count, 1)
        XCTAssertEqual(
            Set(checker.receivedQueries[0].map(\.uniqueID)),
            ["Test.ContentPatcher", "Test.CJBCheats"]
        )
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: viewModel.state.availableUpdates.map {
                ($0.displayName, $0.latestVersion)
            }),
            [
                "CJB Cheats": "3.1.0",
                "Content Patcher": "2.0.0"
            ]
        )
        XCTAssertEqual(viewModel.state.statusLineMessage, "Updates are available for 2 mods.")

        let contentPatcher = try XCTUnwrap(
            viewModel.state.mods.first { $0.displayName == "Content Patcher" }
        )
        let update = try XCTUnwrap(viewModel.state.availableUpdate(for: contentPatcher))
        XCTAssertEqual(update.latestVersion, "2.0.0")
        XCTAssertEqual(update.installedVersion, "1.2.3")

        let auditEntry = try XCTUnwrap(viewModel.state.auditTrail.recentEntries.last)
        XCTAssertEqual(auditEntry.action, .modUpdatesChecked)
        XCTAssertEqual(auditEntry.details["update_count"], "2")
    }

    func testCheckIsRefusedWhileOptOutAndSendsNothing() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        ModManagerPreferences(defaults: defaults).checksForModUpdates = false
        let checker = SpyModUpdateChecker(results: [])
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        await viewModel.checkForModUpdates()

        XCTAssertTrue(checker.receivedQueries.isEmpty)
        XCTAssertTrue(viewModel.state.availableUpdates.isEmpty)
        XCTAssertEqual(
            viewModel.state.statusLineMessage,
            "Enable network update checks to check for mod updates."
        )
    }

    func testUpToDateModsProduceNoAvailableUpdates() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Test.ContentPatcher",
                suggestedVersion: "1.2.3",
                downloadURL: nil
            )
        ])
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL, version: "1.2.3")

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertTrue(viewModel.state.availableUpdates.isEmpty)
        XCTAssertEqual(viewModel.state.statusLineMessage, "All mods are up to date.")
    }

    func testCheckUsesTheCopyThatIsOn() async throws {
        let install = try makeInstall()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Test.Library",
                suggestedVersion: "2.0.0",
                downloadURL: nil
            )
        ])
        for (folderName, enabled, version) in [
            ("A Library", false, "1.0.0"),
            ("B Library", true, "2.0.0"),
            ("C Library", false, "1.0.0")
        ] {
            try makeInstalledMod(
                name: "Library",
                in: install,
                folderName: folderName,
                enabled: enabled,
                version: version,
                uniqueID: "Test.Library"
            )
        }

        let viewModel = makeViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults(),
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertEqual(checker.receivedQueries.first?.map(\.installedVersion), ["2.0.0"])
        XCTAssertTrue(viewModel.state.availableUpdates.isEmpty)
    }

    func testOnlyTheCopyInUseHasAnUpdate() async throws {
        let install = try makeInstall()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Test.Library",
                suggestedVersion: "2.0.0",
                downloadURL: nil
            )
        ])
        for (folderName, enabled, version) in [("A Library", false, "1.0.0"), ("B Library", true, "1.5.0")] {
            try makeInstalledMod(
                name: "Library",
                in: install,
                folderName: folderName,
                enabled: enabled,
                version: version,
                uniqueID: "Test.Library"
            )
        }
        let viewModel = makeViewModel(
            for: install,
            defaults: try makeIsolatedUserDefaults(),
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        let state = viewModel.state
        XCTAssertEqual(state.availableUpdates.map(\.installedVersion), ["1.5.0"])
        XCTAssertEqual(
            state.mods.filter { state.availableUpdate(for: $0) != nil }.map(\.enabledFolderName),
            ["B Library"]
        )
    }

    func testFailedCheckRecordsErrorStatus() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [], error: URLError(.notConnectedToInternet))
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertEqual(viewModel.state.activityStatus?.severity, .error)
        XCTAssertNil(viewModel.state.pendingActionNotice, "Checks run at launch, so they fail quietly.")
        XCTAssertTrue(viewModel.state.availableUpdates.isEmpty)
    }

    func testDisablingUpdateChecksClearsKnownUpdates() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(uniqueID: "Test.ContentPatcher", suggestedVersion: "9.0.0", downloadURL: nil)
        ])
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)
        await viewModel.checkForModUpdates()
        XCTAssertFalse(viewModel.state.availableUpdates.isEmpty)

        await viewModel.setChecksForModUpdates(false)

        XCTAssertTrue(viewModel.state.availableUpdates.isEmpty)
        XCTAssertFalse(ModManagerPreferences(defaults: defaults).checksForModUpdates)
    }

    func testDisablingChecksWhileRequestIsInFlightDiscardsItsResults() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = ControlledModUpdateChecker()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)
        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        let checkTask = Task {
            await viewModel.checkForModUpdates()
        }
        await checker.waitForRequestCount(1)

        await viewModel.setChecksForModUpdates(false)
        await checker.succeedRequest(
            0,
            with: [
                ModUpdateCheckResult(
                    uniqueID: "Test.ContentPatcher",
                    suggestedVersion: "9.0.0",
                    downloadURL: nil
                )
            ]
        )
        await checkTask.value

        XCTAssertFalse(viewModel.state.checksForModUpdates)
        XCTAssertTrue(viewModel.state.availableUpdates.isEmpty)
    }

    func testSlowerOlderCheckCannotOverwriteNewerResults() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = ControlledModUpdateChecker()
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL, version: "1.0.0")
        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)

        let olderCheck = Task {
            await viewModel.checkForModUpdates()
        }
        await checker.waitForRequestCount(1)
        let newerCheck = Task {
            await viewModel.checkForModUpdates()
        }
        await checker.waitForRequestCount(2)

        await checker.succeedRequest(
            1,
            with: [
                ModUpdateCheckResult(
                    uniqueID: "Test.ContentPatcher",
                    suggestedVersion: "3.0.0",
                    downloadURL: nil
                )
            ]
        )
        await newerCheck.value
        await checker.succeedRequest(
            0,
            with: [
                ModUpdateCheckResult(
                    uniqueID: "Test.ContentPatcher",
                    suggestedVersion: "2.0.0",
                    downloadURL: nil
                )
            ]
        )
        await olderCheck.value

        XCTAssertEqual(viewModel.state.availableUpdates.map(\.latestVersion), ["3.0.0"])
    }

    func testDerivesSMAPIVersionFromBundledModAndReportsSMAPIUpdate() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Pathoschild.SMAPI",
                suggestedVersion: "4.5.0",
                downloadURL: nil
            )
        ])

        let consoleCommandsURL = install.modDirectoryURL.appendingPathComponent("ConsoleCommands")
        try FileManager.default.createDirectory(at: consoleCommandsURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Console Commands",
            to: consoleCommandsURL,
            version: "4.1.0",
            uniqueID: "SMAPI.ConsoleCommands"
        )

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertEqual(viewModel.state.detectedSMAPIVersion, "4.1.0")
        XCTAssertEqual(checker.receivedAPIVersions, ["4.1.0"])

        let smapiQuery = try XCTUnwrap(
            checker.receivedQueries.first?.first { $0.uniqueID == "Pathoschild.SMAPI" }
        )
        XCTAssertEqual(smapiQuery.installedVersion, "4.1.0")
        XCTAssertEqual(smapiQuery.updateKeys, ["GitHub:Pathoschild/SMAPI"])

        let smapiUpdate = try XCTUnwrap(viewModel.state.smapiUpdate)
        XCTAssertEqual(smapiUpdate.latestVersion, "4.5.0")
        XCTAssertEqual(smapiUpdate.installedVersion, "4.1.0")
        XCTAssertEqual(smapiUpdate.downloadURL?.absoluteString, "https://smapi.io")
        XCTAssertEqual(
            viewModel.state.statusLineMessage,
            "All mods are up to date. SMAPI 4.5.0 is available."
        )
    }

    func testSkipsSMAPIQueryWhenNoBundledModIsInstalled() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [])
        let modURL = install.modDirectoryURL.appendingPathComponent("ContentPatcher")
        try FileManager.default.createDirectory(at: modURL, withIntermediateDirectories: true)
        try writeManifest(name: "Content Patcher", to: modURL)

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertNil(viewModel.state.detectedSMAPIVersion)
        XCTAssertEqual(checker.receivedAPIVersions, [nil])
        XCTAssertFalse(
            checker.receivedQueries.first?.contains { $0.uniqueID == "Pathoschild.SMAPI" } ?? true
        )
        XCTAssertNil(viewModel.state.smapiUpdate)
    }

    func testUpToDateSMAPIProducesNoSMAPIUpdate() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Pathoschild.SMAPI",
                suggestedVersion: "4.1.0",
                downloadURL: nil
            )
        ])

        let saveBackupURL = install.modDirectoryURL.appendingPathComponent("SaveBackup")
        try FileManager.default.createDirectory(at: saveBackupURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Save Backup",
            to: saveBackupURL,
            version: "4.1.0",
            uniqueID: "SMAPI.SaveBackup"
        )

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        XCTAssertNil(viewModel.state.smapiUpdate)
        XCTAssertEqual(viewModel.state.statusLineMessage, "All mods are up to date.")
    }

    func testUpdateCheckResolvesMissingDependencyPages() async throws {
        let install = try makeInstall()
        let defaults = try makeIsolatedUserDefaults()
        let checker = SpyModUpdateChecker(results: [
            ModUpdateCheckResult(
                uniqueID: "Pathoschild.ContentPatcher",
                suggestedVersion: nil,
                downloadURL: nil,
                pageURL: URL(string: "https://www.nexusmods.com/stardewvalley/mods/1915")
            )
        ])

        let packURL = install.modDirectoryURL.appendingPathComponent("ExamplePack")
        try FileManager.default.createDirectory(at: packURL, withIntermediateDirectories: true)
        try writeManifest(
            name: "Example Pack",
            to: packURL,
            uniqueID: "Test.ExamplePack",
            contentPackForUniqueID: "Pathoschild.ContentPatcher"
        )

        let viewModel = makeViewModel(
            for: install,
            defaults: defaults,
            updateChecker: checker
        )
        await viewModel.chooseModsFolder(install.modDirectoryURL)
        await viewModel.setChecksForModUpdates(true)

        await viewModel.checkForModUpdates()

        let dependencyQuery = try XCTUnwrap(
            checker.receivedQueries.first?.first { $0.uniqueID == "Pathoschild.ContentPatcher" }
        )
        XCTAssertNil(dependencyQuery.installedVersion)
        XCTAssertTrue(dependencyQuery.updateKeys.isEmpty)
        XCTAssertEqual(
            viewModel.state.knownModPageURLs["pathoschild.contentpatcher"]?.absoluteString,
            "https://www.nexusmods.com/stardewvalley/mods/1915"
        )
    }

    func testSearchMatchesUpdatesAvailable() {
        let mod = ModInfo(
            folderName: "Alpha",
            url: URL(fileURLWithPath: "/tmp/Mods/Alpha", isDirectory: true),
            isEnabled: true,
            manifest: nil
        )
        let query = ModSearchQuery("updates:available")

        XCTAssertTrue(query.matches(mod, hasAvailableUpdate: true))
        XCTAssertFalse(query.matches(mod, hasAvailableUpdate: false))
    }

    func testClientDecodesResponseAndRejectsInsecureDownloadURLs() throws {
        let responseJSON = """
        [
            {
                "id": "Pathoschild.ContentPatcher",
                "suggestedUpdate": {
                    "version": "2.7.3",
                    "url": "https://www.nexusmods.com/stardewvalley/mods/1915"
                },
                "metadata": {
                    "main": {
                        "version": "2.7.3",
                        "url": "https://www.nexusmods.com/stardewvalley/mods/1915"
                    }
                },
                "errors": []
            },
            {
                "id": "Some.OtherMod",
                "suggestedUpdate": {
                    "version": "1.1.0",
                    "url": "http://insecure.example/mod"
                }
            },
            {
                "id": "Up.ToDateMod",
                "suggestedUpdate": null,
                "errors": ["ignored"]
            }
        ]
        """

        let results = try SMAPIModUpdateClient.decodeResults(from: Data(responseJSON.utf8))

        XCTAssertEqual(results.count, 3)
        XCTAssertEqual(results[0].suggestedVersion, "2.7.3")
        XCTAssertEqual(
            results[0].downloadURL?.absoluteString,
            "https://www.nexusmods.com/stardewvalley/mods/1915"
        )
        XCTAssertEqual(
            results[0].pageURL?.absoluteString,
            "https://www.nexusmods.com/stardewvalley/mods/1915"
        )
        XCTAssertEqual(results[1].suggestedVersion, "1.1.0")
        XCTAssertNil(results[1].downloadURL, "Non-HTTPS download URLs must be discarded.")
        XCTAssertNil(results[1].pageURL)
        XCTAssertNil(results[2].suggestedVersion)
    }
}

private final class SpyModUpdateChecker: ModUpdateChecking, @unchecked Sendable {
    private(set) var receivedQueries: [[ModUpdateQuery]] = []
    private(set) var receivedAPIVersions: [String?] = []
    private let results: [ModUpdateCheckResult]
    private let error: Error?

    init(results: [ModUpdateCheckResult], error: Error? = nil) {
        self.results = results
        self.error = error
    }

    func checkForUpdates(
        _ queries: [ModUpdateQuery],
        apiVersion: String?
    ) async throws -> [ModUpdateCheckResult] {
        receivedQueries.append(queries)
        receivedAPIVersions.append(apiVersion)
        if let error {
            throw error
        }
        return results
    }
}

private final class OversizedResponseURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "application/json",
                    "Content-Length": "128"
                ]
              )
        else {
            client?.urlProtocol(
                self,
                didFailWithError: URLError(.badServerResponse)
            )
            return
        }

        client?.urlProtocol(
            self,
            didReceive: response,
            cacheStoragePolicy: .notAllowed
        )
        client?.urlProtocol(self, didLoad: Data("[]".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class UndeclaredOversizedResponseURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              )
        else {
            client?.urlProtocol(
                self,
                didFailWithError: URLError(.badServerResponse)
            )
            return
        }

        client?.urlProtocol(
            self,
            didReceive: response,
            cacheStoragePolicy: .notAllowed
        )
        client?.urlProtocol(
            self,
            didLoad: Data(repeating: 0x20, count: 17)
        )
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private actor ControlledModUpdateChecker: ModUpdateChecking {
    private var requestCount = 0
    private var pending: [Int: CheckedContinuation<[ModUpdateCheckResult], any Error>] = [:]

    func checkForUpdates(
        _ queries: [ModUpdateQuery],
        apiVersion: String?
    ) async throws -> [ModUpdateCheckResult] {
        let requestID = requestCount
        requestCount += 1
        return try await withCheckedThrowingContinuation { continuation in
            pending[requestID] = continuation
        }
    }

    func waitForRequestCount(_ expectedCount: Int) async {
        while requestCount < expectedCount {
            await Task.yield()
        }
    }

    func succeedRequest(_ requestID: Int, with results: [ModUpdateCheckResult]) {
        pending.removeValue(forKey: requestID)?.resume(returning: results)
    }
}
