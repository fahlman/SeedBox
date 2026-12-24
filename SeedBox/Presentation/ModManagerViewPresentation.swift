import SwiftUI

struct ModManagerViewPresentation {
    var sheet: ModManagerSheet?
    var alert: ModManagerAlert?
    var isAddingMods = false
    var isChoosingModsFolder = false
    var isImportingModSet = false
    var isExportingModSet = false
    var exportedModSet: ExportableModSet?
    var isDropTargeted = false
    var remembersSourceCleanupChoice = false
    var isShowingModInspector = false
    var hasHandledLaunchModUpdateCheck = false
    var importPreviewRequestID: UUID?
    /// A finished import preview that waits for the open sheet to close.
    var waitingImportPreview: ModImportPreviewSession?
    private(set) var actionNotices = NoticeTurn<ActionNotice>()
    private(set) var lastSessionNotices = NoticeTurn<LastSessionNotice>()
    private(set) var sourceCleanupOffers = NoticeTurn<SourceCleanupOffer>()

    var isPreparingImport: Bool {
        importPreviewRequestID != nil || waitingImportPreview != nil
    }

    /// Shows a notice about the last game session once. While another alert is
    /// open it does nothing, so try again when that alert closes.
    mutating func showLastSessionNotice(_ notice: LastSessionNotice) {
        if let notice = lastSessionNotices.next(notice, isAlertOpen: alert != nil) {
            alert = .lastSessionNotice(notice)
        }
    }

    /// Shows what the last action has to say, in the same way. Returns whether
    /// it is shown now.
    mutating func showActionNotice(_ notice: ActionNotice) -> Bool {
        guard let notice = actionNotices.next(notice, isAlertOpen: alert != nil) else {
            return false
        }
        alert = .actionNotice(notice)
        return true
    }

    mutating func dismissAlert() {
        alert = nil
    }

    mutating func dismissSheet() {
        sheet = nil
    }

    /// Decides which sheet the window shows.
    ///
    /// A problem search keeps its own sheet until it ends, because the mods stay
    /// in a test setup until then. An import preview and the question about the
    /// original files wait for the open sheet to close, because it can hold
    /// something half-typed.
    mutating func updateSheet(
        isSearchingForProblemMod: Bool,
        sourceCleanupOffer: SourceCleanupOffer?
    ) {
        guard !isSearchingForProblemMod else {
            if sheet?.id != ModManagerSheet.bisection.id {
                sheet = .bisection
            }
            return
        }

        switch sheet {
        case .bisection:
            sheet = nil
        case .sourceCleanup(let offer) where offer.id != sourceCleanupOffer?.id:
            sheet = nil
        default:
            break
        }
        guard sheet == nil else {
            return
        }

        if let offer = sourceCleanupOffers.next(sourceCleanupOffer, isAlertOpen: false) {
            remembersSourceCleanupChoice = false
            sheet = .sourceCleanup(offer)
        } else if let preview = waitingImportPreview {
            waitingImportPreview = nil
            sheet = .importPreview(preview)
        }
    }
}

/// Decides when a waiting notice is shown: one at a time, and each only once.
struct NoticeTurn<Notice: Identifiable> {
    /// Clearing a shown notice from the app's state can wait behind other work,
    /// and it must not come back in the meantime.
    private var lastShownID: Notice.ID?

    /// The notice to show now, or nil if it was already shown or another alert
    /// is open. A notice that has to wait is offered again when that alert closes.
    mutating func next(_ waiting: Notice?, isAlertOpen: Bool) -> Notice? {
        guard !isAlertOpen, let waiting, waiting.id != lastShownID else {
            return nil
        }

        lastShownID = waiting.id
        return waiting
    }
}

enum ModManagerSheet: Identifiable {
    case modSetEditor(ModSetEditorMode)
    case importPreview(ModImportPreviewSession)
    case sourceCleanup(SourceCleanupOffer)
    case problems
    case activity
    case restoreHistory
    case modSetComparison(ModSetComparison)
    case bisection

    var id: String {
        switch self {
        case .modSetEditor(let mode):
            return "mod-set-editor-\(mode.id)"
        case .importPreview(let preview):
            return "import-preview-\(preview.id)"
        case .sourceCleanup(let offer):
            return "source-cleanup-\(offer.id)"
        case .problems:
            return "problems"
        case .activity:
            return "activity"
        case .restoreHistory:
            return "restore-history"
        case .modSetComparison(let comparison):
            return "mod-set-comparison-\(comparison.id)"
        case .bisection:
            return "bisection"
        }
    }
}

enum ModManagerAlert: Identifiable {
    case deleteMod(ModInfo)
    case deleteModSet(ModSet)
    case switchModSet(ModSet)
    case dependency(DependencyConfirmation)
    case lastSessionNotice(LastSessionNotice)
    case modUpdateNetworkAccess
    case actionNotice(ActionNotice)

    var id: String {
        switch self {
        case .deleteMod(let mod):
            return "delete-mod-\(mod.id)"
        case .deleteModSet(let set):
            return "delete-mod-set-\(set.id)"
        case .switchModSet(let set):
            return "switch-mod-set-\(set.id)"
        case .dependency(let confirmation):
            return "dependency-\(confirmation.id)"
        case .lastSessionNotice(let notice):
            return "last-session-notice-\(notice.id)"
        case .modUpdateNetworkAccess:
            return "mod-update-network-access"
        case .actionNotice(let notice):
            return "action-notice-\(notice.id)"
        }
    }

    var title: String {
        switch self {
        case .deleteMod:
            return AppStrings.Alerts.deleteModTitle
        case .deleteModSet:
            return AppStrings.Alerts.deleteModSetTitle
        case .switchModSet(let set):
            return AppStrings.Alerts.switchModSetTitle(set.name)
        case .dependency(let confirmation):
            return confirmation.title
        case .lastSessionNotice:
            return AppStrings.Alerts.lastSessionNoticeTitle
        case .modUpdateNetworkAccess:
            return AppStrings.Alerts.allowModUpdateNetworkAccessTitle
        case .actionNotice(let notice):
            return notice.title
        }
    }
}

struct DependencyConfirmation: Identifiable {
    var id = UUID()
    var title: String
    var message: String
    var confirmTitle: String
    var confirmRole: ButtonRole?
    var action: DependencyConfirmationAction
    var repairTitle: String?
    var repairRole: ButtonRole?
    var repairAction: DependencyConfirmationAction?

    init(
        title: String,
        message: String,
        confirmTitle: String,
        confirmRole: ButtonRole?,
        action: DependencyConfirmationAction,
        repairTitle: String? = nil,
        repairRole: ButtonRole? = nil,
        repairAction: DependencyConfirmationAction? = nil
    ) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.confirmRole = confirmRole
        self.action = action
        self.repairTitle = repairTitle
        self.repairRole = repairRole
        self.repairAction = repairAction
    }
}

enum DependencyConfirmationAction {
    case setMod(ModInfo, enabled: Bool)
    case setMods([ModInfo], enabled: Bool)
    case selectModSet(String)
}
