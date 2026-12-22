import SwiftUI

struct ModList: View {
    var mods: [ModInfo]
    var canManageMods: Bool
    var canAddMods: Bool
    var showsStateColumn: Bool
    var canEditModStates: Bool
    var modFolderName: String
    @Binding var selectedModIDs: Set<String>
    var availableUpdate: (ModInfo) -> ModAvailableUpdate?
    var inheritanceContext: ModSetInheritanceContext?
    var canRevertToBase: (ModInfo) -> Bool
    var addMods: () -> Void
    var requestSetMods: ([ModInfo], Bool) -> Void
    var revealMod: (ModInfo) -> Void
    var requestDeleteMod: (ModInfo) -> Void
    var revertModToBase: (ModInfo) -> Void
    @SceneStorage("modList.sortColumn") private var storedSortColumn = ModListSortColumn.mod.rawValue
    @SceneStorage("modList.sortDirection") private var storedSortDirection = ModListSortDirection.forward.rawValue

    private var rows: [ModTableRow] {
        mods.map { mod in
            ModTableRow(mod: mod, availableUpdate: availableUpdate(mod))
        }
        .sorted(using: currentSortOrder)
    }

    var body: some View {
        if mods.isEmpty {
            EmptyModList(
                canAddMods: canAddMods,
                modFolderName: modFolderName,
                addMods: addMods
            )
        } else {
            Table(rows, selection: $selectedModIDs, sortOrder: sortOrderBinding) {
                if showsStateColumn {
                    TableColumn(AppStrings.Table.state, value: \.enabledSortText) { row in
                        HStack(spacing: 6) {
                            Toggle(row.mod.displayName, isOn: Binding(
                                get: { row.mod.isEnabled },
                                set: { enabled in
                                    requestSetMods([row.mod], enabled)
                                }
                            ))
                            .labelsHidden()
                            .disabled(!canEditModStates)

                            overrideIndicator(for: row.mod)
                        }
                    }
                    .width(min: 76, ideal: 100, max: 130)
                }

                TableColumn(AppStrings.Table.mod, value: \.nameSortText) { row in
                    ModNameCell(mod: row.mod)
                }

                TableColumn(AppStrings.Table.author, value: \.authorText) { row in
                    Text(row.authorText)
                        .lineLimit(1)
                }
                .width(min: 130, ideal: 170, max: 240)

                TableColumn(AppStrings.Table.type, value: \.typeText) { row in
                    Text(row.typeText)
                        .lineLimit(1)
                }
                .width(min: 120, ideal: 150, max: 180)

                TableColumn(AppStrings.Table.updates, value: \.updateSortText) { row in
                    if let availableUpdate = row.availableUpdate {
                        Label(availableUpdate.latestVersion, systemImage: "arrow.up.circle.fill")
                            .labelStyle(.tintedSymbol(.blue))
                            .lineLimit(1)
                            .help(AppStrings.ModInspector.updateAvailable(availableUpdate.latestVersion))
                            .accessibilityLabel(AppStrings.ModInspector.updateAvailable(availableUpdate.latestVersion))
                    } else {
                        Text(row.updateSourceText)
                            .lineLimit(1)
                    }
                }
                .width(min: 110, ideal: 130, max: 170)
            }
            .contextMenu(forSelectionType: ModTableRow.ID.self) { clickedModIDs in
                rowMenu(for: clickedModIDs)
            }
            .onSpaceKey {
                switchSelectedMods()
            }
        }
    }

    /// Space does what the checkbox does, for all selected mods.
    private func switchSelectedMods() -> KeyPress.Result {
        let selectedMods = mods.filter { selectedModIDs.contains($0.id) }
        guard canEditModStates, !selectedMods.isEmpty else {
            return .ignored
        }

        requestSetMods(selectedMods, selectedMods.contains { !$0.isEnabled })
        return .handled
    }

    /// The menu for the row that was clicked, which isn't always the selected
    /// one. Only Enable and Disable work on more than one mod.
    @ViewBuilder
    private func rowMenu(for clickedModIDs: Set<ModTableRow.ID>) -> some View {
        let clickedMods = mods.filter { clickedModIDs.contains($0.id) }
        if let mod = clickedMods.first {
            Button {
                requestSetMods(clickedMods, true)
            } label: {
                Label(AppStrings.Table.enable, systemImage: ModManagerCommand.enableSelectedMods.systemImage)
            }
            .disabled(!canEditModStates || clickedMods.allSatisfy(\.isEnabled))

            Button {
                requestSetMods(clickedMods, false)
            } label: {
                Label(AppStrings.Table.disable, systemImage: ModManagerCommand.disableSelectedMods.systemImage)
            }
            .disabled(!canEditModStates || !clickedMods.contains(where: \.isEnabled))

            Divider()

            if inheritanceContext != nil {
                Button {
                    revertModToBase(mod)
                } label: {
                    Label(AppStrings.Table.revertToBaseSet, systemImage: "arrow.uturn.backward")
                }
                .disabled(clickedModIDs.count > 1 || !canRevertToBase(mod))

                Divider()
            }

            Button {
                revealMod(mod)
            } label: {
                Label(AppStrings.Toolbar.revealInFinder, systemImage: "eye")
            }
            .disabled(clickedModIDs.count > 1 || !canManageMods)

            Button(role: .destructive) {
                requestDeleteMod(mod)
            } label: {
                Label(AppStrings.Toolbar.deleteMod, systemImage: "trash")
            }
            .disabled(clickedModIDs.count > 1 || !canEditModStates)
        }
    }

    /// Marks only mods whose state is a local override of the base set. Inherited
    /// mods are left unmarked so the table stays quiet when a set inherits; the
    /// sidebar already signals that the set has a base.
    @ViewBuilder
    private func overrideIndicator(for mod: ModInfo) -> some View {
        if inheritanceContext?.state(for: mod) == .overridden {
            Label(AppStrings.Table.changedInThisSet, systemImage: "pencil.circle.fill")
                .labelStyle(.tintedSymbol(.orange))
                .labelStyle(.iconOnly)
                .font(.caption2)
                .help(AppStrings.Table.changedInThisSet)
        }
    }

    private var sortOrderBinding: Binding<[KeyPathComparator<ModTableRow>]> {
        Binding(
            get: { currentSortOrder },
            set: { newSortOrder in
                guard let descriptor = ModListSortDescriptor(comparator: newSortOrder.first) else {
                    return
                }

                storedSortColumn = descriptor.column.rawValue
                storedSortDirection = descriptor.direction.rawValue
            }
        )
    }

    private var currentSortOrder: [KeyPathComparator<ModTableRow>] {
        var column = ModListSortColumn(rawValue: storedSortColumn) ?? .mod
        if column == .state && !showsStateColumn {
            column = .mod
        }
        let direction = ModListSortDirection(rawValue: storedSortDirection) ?? .forward
        return [column.comparator(direction: direction)]
    }
}

private struct ModListSortDescriptor {
    var column: ModListSortColumn
    var direction: ModListSortDirection

    init?(comparator: KeyPathComparator<ModTableRow>?) {
        guard let comparator,
              let column = ModListSortColumn(comparator: comparator)
        else {
            return nil
        }

        self.column = column
        direction = ModListSortDirection(sortOrder: comparator.order)
    }
}

private enum ModListSortColumn: String {
    case state
    case mod
    case author
    case type
    case updates

    init?(comparator: KeyPathComparator<ModTableRow>) {
        if comparator.keyPath == \ModTableRow.enabledSortText {
            self = .state
        } else if comparator.keyPath == \ModTableRow.nameSortText {
            self = .mod
        } else if comparator.keyPath == \ModTableRow.authorText {
            self = .author
        } else if comparator.keyPath == \ModTableRow.typeText {
            self = .type
        } else if comparator.keyPath == \ModTableRow.updateSortText {
            self = .updates
        } else {
            return nil
        }
    }

    func comparator(direction: ModListSortDirection) -> KeyPathComparator<ModTableRow> {
        switch self {
        case .state:
            return KeyPathComparator(\ModTableRow.enabledSortText, order: direction.sortOrder)
        case .mod:
            return KeyPathComparator(\ModTableRow.nameSortText, order: direction.sortOrder)
        case .author:
            return KeyPathComparator(\ModTableRow.authorText, order: direction.sortOrder)
        case .type:
            return KeyPathComparator(\ModTableRow.typeText, order: direction.sortOrder)
        case .updates:
            return KeyPathComparator(\ModTableRow.updateSortText, order: direction.sortOrder)
        }
    }
}

private enum ModListSortDirection: String {
    case forward
    case reverse

    init(sortOrder: SortOrder) {
        self = sortOrder == .reverse ? .reverse : .forward
    }

    var sortOrder: SortOrder {
        switch self {
        case .forward:
            return .forward
        case .reverse:
            return .reverse
        }
    }
}
