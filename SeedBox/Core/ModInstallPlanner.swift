import Foundation

enum ModInstallIdentity: Hashable {
    case uniqueID(String)
    case folderToken(String)
}

enum ModInstallPlanner {
    static func destinationFolderName(
        for sourceFolderName: String,
        enabled: Bool
    ) -> String {
        let enabledFolderName = sourceFolderName.trimmingPrefix(Character("."))
        return enabled ? enabledFolderName : ".\(enabledFolderName)"
    }

    static func identity(for candidate: ModInstallCandidate) -> ModInstallIdentity? {
        candidate.manifest?.normalizedUniqueID.map(ModInstallIdentity.uniqueID)
    }

    static func previewAction(
        candidate: ModInstallCandidate,
        existingMod: InstalledModLocation
    ) -> ModImportPreviewAction {
        guard let candidateVersion = candidate.manifest?.version?.trimmedNonEmpty,
              let existingVersion = existingMod.version
        else {
            return .replace
        }

        switch ModVersionComparator.compare(candidateVersion, to: existingVersion) {
        case .orderedDescending:
            return .update
        case .orderedAscending:
            return .downgrade
        case .orderedSame:
            return .reinstall
        }
    }

    static func replacementKind(
        candidate: ModInstallCandidate,
        existingMod: InstalledModLocation
    ) -> ModReplacementKind {
        previewAction(candidate: candidate, existingMod: existingMod).replacementKind ?? .replace
    }

    static func sameFileURL(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.resolvingSymlinksInPath().path
            == rhs.standardizedFileURL.resolvingSymlinksInPath().path
    }

    static func skippedResult(
        for candidate: ModInstallCandidate,
        existingMod: InstalledModLocation,
        reason: SkippedModInstallReason
    ) -> SkippedModInstallResult {
        skippedResult(
            for: candidate,
            existingURL: existingMod.url,
            existingVersion: existingMod.version,
            fallbackName: existingMod.displayName,
            reason: reason
        )
    }

    static func skippedResult(
        for candidate: ModInstallCandidate,
        existingURL: URL?,
        existingVersion: String? = nil,
        fallbackName: String? = nil,
        reason: SkippedModInstallReason
    ) -> SkippedModInstallResult {
        SkippedModInstallResult(
            sourceURL: candidate.sourceURL,
            existingURL: existingURL,
            displayName: displayName(for: candidate, fallback: fallbackName),
            selectedVersion: candidate.manifest?.version?.trimmedNonEmpty,
            existingVersion: existingVersion,
            reason: reason
        )
    }

    static func displayName(
        for candidate: ModInstallCandidate,
        fallback: String? = nil
    ) -> String {
        candidate.manifest?.displayName
            ?? fallback
            ?? candidate.destinationFolderName.trimmingPrefix(Character("."))
    }
}
