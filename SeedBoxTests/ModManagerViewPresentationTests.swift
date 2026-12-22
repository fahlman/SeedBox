import XCTest
@testable import SeedBox

final class ModManagerViewPresentationTests: SeedBoxTestCase {
    func testAnImportPreviewWaitsForTheOpenSheetToClose() {
        var presentation = ModManagerViewPresentation(sheet: .modSetEditor(.create))
        presentation.waitingImportPreview = makeImportPreview()

        presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: nil)

        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.modSetEditor(.create).id)
        XCTAssertTrue(presentation.isPreparingImport)

        presentation.dismissSheet()
        presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: nil)

        guard case .importPreview = presentation.sheet else {
            return XCTFail("Expected the import preview")
        }
        XCTAssertFalse(presentation.isPreparingImport)
    }

    func testAProblemSearchKeepsItsSheetUntilItEnds() {
        var presentation = ModManagerViewPresentation(sheet: .problems)
        presentation.waitingImportPreview = makeImportPreview()

        presentation.updateSheet(isSearchingForProblemMod: true, sourceCleanupOffer: nil)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.bisection.id)

        presentation.sheet = .activity
        presentation.updateSheet(isSearchingForProblemMod: true, sourceCleanupOffer: nil)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.bisection.id)

        presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: nil)
        guard case .importPreview = presentation.sheet else {
            return XCTFail("Expected the import preview")
        }
    }

    func testTheQuestionAboutOriginalFilesWaitsAndIsAskedOnce() {
        let offer = SourceCleanupOffer(candidates: [], importSummary: "Added 1 mod.")
        var presentation = ModManagerViewPresentation(sheet: .modSetEditor(.create))
        presentation.remembersSourceCleanupChoice = true

        presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: offer)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.modSetEditor(.create).id)

        presentation.dismissSheet()
        presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: offer)
        XCTAssertEqual(presentation.sheet?.id, ModManagerSheet.sourceCleanup(offer).id)
        XCTAssertFalse(presentation.remembersSourceCleanupChoice)

        // The answer reaches the app's state only after the sheet has closed.
        presentation.dismissSheet()
        presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: offer)
        XCTAssertNil(presentation.sheet)
    }

    func testASheetClosesWhenItsSubjectIsGone() {
        let offer = SourceCleanupOffer(candidates: [], importSummary: "Added 1 mod.")
        for sheet in [ModManagerSheet.bisection, .sourceCleanup(offer)] {
            var presentation = ModManagerViewPresentation(sheet: sheet)
            presentation.updateSheet(isSearchingForProblemMod: false, sourceCleanupOffer: nil)
            XCTAssertNil(presentation.sheet)
        }
    }

    func testAddingMoreModsWaitsUntilTheModsAreCheckedAndAdded() {
        var presentation = ModManagerViewPresentation()
        XCTAssertNil(presentation.addModsActivity)
        XCTAssertFalse(presentation.isBusyAddingMods)

        presentation.importPreviewRequestID = UUID()
        XCTAssertEqual(presentation.addModsActivity, .checking)
        XCTAssertTrue(presentation.isBusyAddingMods)

        // Nothing is being checked while a finished preview waits for a sheet.
        presentation.importPreviewRequestID = nil
        presentation.waitingImportPreview = makeImportPreview()
        XCTAssertNil(presentation.addModsActivity)
        XCTAssertTrue(presentation.isBusyAddingMods)

        presentation.waitingImportPreview = nil
        presentation.additionsInProgress = 1
        XCTAssertEqual(presentation.addModsActivity, .adding)
        XCTAssertTrue(presentation.isBusyAddingMods)
    }

    private func makeImportPreview() -> ModImportPreviewSession {
        ModImportPreviewSession(preview: ModImportPreview(sourceURLs: [], items: []))
    }
}
