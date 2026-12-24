import AppKit
import Foundation

/// The result of a main-actor side effect that may need to flow back into the
/// canonical state owned by the service actor.
enum WorkspaceActionOutcome {
    case completed
    /// It failed or was refused, for the reason in the message.
    case failed(String)
    /// The saved bookmark isn't working right now, so the state's folder-access
    /// flag must drop. The message is nil when the same failure was already
    /// reported.
    case folderAccessLost(String?)
}

@MainActor
final class ModManagerWorkspacePresenter {
    private let folderAccess: SecurityScopedFolderAccess
    private let failureReporter: FolderAccessFailureReporter

    init(folderAccess: SecurityScopedFolderAccess) {
        self.folderAccess = folderAccess
        failureReporter = FolderAccessFailureReporter()
    }

    func revealModsFolder(readiness: ModManagerReadiness, install: StardewInstall) -> WorkspaceActionOutcome {
        if let blockedMessage = readiness.managementBlockedMessage {
            return .failed(blockedMessage)
        }

        return revealWithFolderAccess(
            [install.modDirectoryURL],
            failureMessage: { AppStrings.Status.couldNotRevealModsFolder($0) }
        )
    }

    func revealArchivedModsFolder(install: StardewInstall) -> WorkspaceActionOutcome {
        do {
            try FileManager.default.createDirectory(
                at: install.archivedModsDirectoryURL,
                withIntermediateDirectories: true
            )
            NSWorkspace.shared.activateFileViewerSelecting([install.archivedModsDirectoryURL])
            return .completed
        } catch {
            return .failed(
                AppStrings.Status.couldNotRevealArchivedMods(error.localizedDescription)
            )
        }
    }

    func revealMod(_ mod: ModInfo, readiness: ModManagerReadiness) -> WorkspaceActionOutcome {
        if let blockedMessage = readiness.managementBlockedMessage {
            return .failed(blockedMessage)
        }

        return revealWithFolderAccess(
            [mod.url],
            failureMessage: {
                AppStrings.Status.couldNotRevealMod(mod.displayName, errorDescription: $0)
            }
        )
    }

    private func revealWithFolderAccess(
        _ urls: [URL],
        failureMessage: (String) -> String
    ) -> WorkspaceActionOutcome {
        do {
            try folderAccess.withAccess {
                NSWorkspace.shared.activateFileViewerSelecting(urls)
            }
            failureReporter.noteSuccess()
            return .completed
        } catch let error as SecurityScopedFolderAccessError {
            return .folderAccessLost(failureReporter.reportLostAccess(error))
        } catch {
            return .failed(failureMessage(error.localizedDescription))
        }
    }
}
