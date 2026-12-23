import XCTest
@testable import SeedBox

final class ModSetEditorModeTests: XCTestCase {
    private let base = ModSet(id: "base", name: "Base", disabledFolderNames: [])
    private let other = ModSet(id: "other", name: "Other", disabledFolderNames: [])

    func testEditStartsWithTheCurrentBaseAndSavesTheChosenOne() {
        let set = ModSet(id: "set", name: "Set", disabledFolderNames: [], parentID: "base")
        let mode = ModSetEditorMode.edit(set)
        let available = [base, other]

        XCTAssertEqual(mode.initialBaseSelection(in: available), "base")
        XCTAssertEqual(mode.parentID(forBaseSelection: "base", in: available), "base")
        XCTAssertEqual(mode.parentID(forBaseSelection: "other", in: available), "other")
        XCTAssertNil(mode.parentID(forBaseSelection: nil, in: available))
    }

    func testEditingASetWithAMissingBaseKeepsItsLinkUnlessAnotherIsChosen() {
        let orphan = ModSet(id: "set", name: "Set", disabledFolderNames: [], parentID: "deleted")
        let mode = ModSetEditorMode.edit(orphan)
        let available = [base, other]

        XCTAssertNil(mode.initialBaseSelection(in: available))
        XCTAssertEqual(mode.parentID(forBaseSelection: nil, in: available), "deleted")
        XCTAssertEqual(mode.parentID(forBaseSelection: "other", in: available), "other")
    }
}
