import Foundation

/// Checks for mod updates against the SMAPI web API, the community service
/// SMAPI itself uses. One fixed HTTPS endpoint. The request carries each mod's
/// unique ID, installed version, and manifest update keys, the unique IDs of
/// missing dependencies, and a SMAPI version. Its User-Agent names Seed Box, its
/// version, and macOS. The privacy texts in Settings and Help list all of this,
/// so a change here changes them too.
struct SMAPIModUpdateClient: ModUpdateChecking {
    static let endpoint = URL(string: "https://smapi.io/api/v3.0/mods")!
    static let maximumResponseByteCount = 8 * 1_024 * 1_024

    private let session: URLSession
    private let responseByteLimit: Int

    init(
        session: URLSession,
        maximumResponseByteCount: Int = SMAPIModUpdateClient.maximumResponseByteCount
    ) {
        self.session = session
        responseByteLimit = maximumResponseByteCount
    }

    /// Sends requests to the real service.
    static func live() -> SMAPIModUpdateClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpAdditionalHeaders = [
            "User-Agent": "SeedBox/\(Bundle.main.shortVersionText) (macOS)"
        ]
        return SMAPIModUpdateClient(session: URLSession(configuration: configuration))
    }

    /// The SMAPI version assumed when none can be detected from the Mods
    /// folder; the API uses it to filter updates that need newer SMAPI.
    static let fallbackAPIVersion = "4.0.0"

    func checkForUpdates(
        _ queries: [ModUpdateQuery],
        apiVersion: String?
    ) async throws -> [ModUpdateCheckResult] {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try Self.requestBody(for: queries, apiVersion: apiVersion)

        AppLog.updateCheck.debug("Checking updates for \(queries.count, privacy: .public) entries.")
        let (bytes, response) = try await session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode)
        else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            AppLog.updateCheck.error("Update check failed with HTTP status \(statusCode, privacy: .public).")
            throw ModUpdateCheckError.httpStatus(statusCode)
        }

        let data = try await Self.collectResponse(
            bytes,
            response: response,
            maximumByteCount: responseByteLimit
        )
        do {
            return try Self.decodeResults(from: data)
        } catch {
            AppLog.updateCheck.error("Update check response couldn't be decoded: \(error)")
            throw error
        }
    }

    static func requestBody(for queries: [ModUpdateQuery], apiVersion: String?) throws -> Data {
        try JSONEncoder().encode(
            RequestBody(
                mods: queries.map(RequestMod.init),
                apiVersion: readableVersion(apiVersion) ?? fallbackAPIVersion
            )
        )
    }

    /// The version if the service can read it. One version it can't read makes
    /// it answer the whole request with an empty list, so no mod gets an update.
    static func readableVersion(_ version: String?) -> String? {
        let format = /((?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){1,2})(?:-[0-9A-Za-z]+(?:[.\-][0-9A-Za-z]+)*)?(?:\+[0-9A-Za-z]+(?:[.\-][0-9A-Za-z]+)*)?/
        guard let version = version?.trimmedNonEmpty,
              let numbers = version.wholeMatch(of: format)?.output.1
                .split(separator: ".")
                .map({ Int32($0) }),
              !numbers.contains(nil),
              numbers.contains(where: { $0 != 0 })
        else {
            return nil
        }

        return version
    }

    private static func collectResponse(
        _ bytes: URLSession.AsyncBytes,
        response: URLResponse,
        maximumByteCount: Int
    ) async throws -> Data {
        if response.expectedContentLength > Int64(maximumByteCount) {
            throw ModUpdateCheckError.responseTooLarge(
                maximumByteCount: maximumByteCount
            )
        }

        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(Int(response.expectedContentLength))
        }

        for try await byte in bytes {
            guard data.count < maximumByteCount else {
                throw ModUpdateCheckError.responseTooLarge(
                    maximumByteCount: maximumByteCount
                )
            }
            data.append(byte)
        }
        return data
    }

    static func decodeResults(from data: Data) throws -> [ModUpdateCheckResult] {
        try JSONDecoder().decode([ResponseMod].self, from: data).map { responseMod in
            ModUpdateCheckResult(
                uniqueID: responseMod.id,
                suggestedVersion: responseMod.suggestedUpdate?.version,
                downloadURL: httpsURL(from: responseMod.suggestedUpdate?.url),
                pageURL: httpsURL(from: responseMod.metadata?.main?.url)
            )
        }
    }

    private static func httpsURL(from urlText: String?) -> URL? {
        urlText
            .flatMap(URL.init(string:))
            .flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
    }

    private struct RequestBody: Encodable {
        var mods: [RequestMod]
        var apiVersion: String
        var platform = "Mac"
        // Extended metadata carries each mod's main page URL, which powers
        // the "Get Mod" links for missing dependencies.
        var includeExtendedMetadata = true
    }

    private struct RequestMod: Encodable {
        var id: String
        var updateKeys: [String]
        var installedVersion: String?

        init(_ query: ModUpdateQuery) {
            id = query.uniqueID
            updateKeys = query.updateKeys
            installedVersion = SMAPIModUpdateClient.readableVersion(query.installedVersion)
        }
    }

    private struct ResponseMod: Decodable {
        var id: String
        var suggestedUpdate: SuggestedUpdate?
        var metadata: ResponseMetadata?
    }

    private struct SuggestedUpdate: Decodable {
        var version: String?
        var url: String?
    }

    private struct ResponseMetadata: Decodable {
        var main: ResponseModPage?
    }

    private struct ResponseModPage: Decodable {
        var url: String?
    }
}

enum ModUpdateCheckError: Error, Equatable, LocalizedError, Sendable {
    case httpStatus(Int)
    case responseTooLarge(maximumByteCount: Int)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let statusCode):
            String(localized: "SMAPI update service returned HTTP \(statusCode).")
        case .responseTooLarge:
            String(localized: "SMAPI update service returned more data than Seed Box can process safely.")
        }
    }
}

private extension Bundle {
    var shortVersionText: String {
        (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }
}
