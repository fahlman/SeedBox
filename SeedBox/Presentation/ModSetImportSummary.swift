/// What importing a Mod Set file would do on this Mac.
struct ModSetImportSummary: Equatable {
    /// The name the set gets if the one in the file is taken.
    var newName: String?
    var turnedOffModCount: Int
    var missingModCount: Int

    init(document: SeedBoxSetDocument, state: ModManagerState) {
        let set = SeedBoxSetCodec.modSet(from: document)
        let importedSet = SeedBoxSetCodec.importedModSet(
            from: document,
            existingSets: state.modSets
        )
        let turnedOffTokens = Set(
            set.disabledFolderNames.map(\.normalizedFolderToken)
        )
        let installedTokens = state.mods.map(\.enabledFolderName.normalizedFolderToken)

        newName = importedSet.name == set.name.trimmedNonEmpty ? nil : importedSet.name
        turnedOffModCount = turnedOffTokens.count
        missingModCount = turnedOffTokens.subtracting(installedTokens).count
    }

    var message: String {
        var sentences = [
            turnedOffModCount == 0
                ? AppStrings.Alerts.importTurnsOnEveryMod
                : AppStrings.Alerts.importTurnsOffMods(count: turnedOffModCount)
        ]
        if missingModCount > 0 {
            sentences.append(AppStrings.Alerts.importMissingMods(count: missingModCount))
        }
        if let newName {
            sentences.append(AppStrings.Alerts.importIsRenamed(to: newName))
        }
        sentences.append(AppStrings.Alerts.importChangesNoModsYet)
        return sentences.joined(separator: " ")
    }
}
