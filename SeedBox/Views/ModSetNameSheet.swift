import SwiftUI

enum ModSetEditorMode: Identifiable {
    case create
    case duplicate(ModSet)
    case edit(ModSet)

    var id: String {
        switch self {
        case .create:
            return "create"
        case .duplicate(let set):
            return "duplicate-\(set.id)"
        case .edit(let set):
            return "edit-\(set.id)"
        }
    }

    var title: String {
        switch self {
        case .create:
            return AppStrings.ModSetEditor.createTitle
        case .duplicate:
            return AppStrings.ModSetEditor.duplicateTitle
        case .edit:
            return AppStrings.ModSetEditor.editTitle
        }
    }

    var actionTitle: String {
        switch self {
        case .create:
            return AppStrings.ModSetEditor.createAction
        case .duplicate:
            return AppStrings.ModSetEditor.duplicateAction
        case .edit:
            return AppStrings.ModSetEditor.editAction
        }
    }

    var initialName: String {
        switch self {
        case .create:
            return AppStrings.ModSetNames.newSet
        case .duplicate(let set):
            return AppStrings.ModSetNames.copiedSetName(set.name)
        case .edit(let set):
            return set.name
        }
    }

    /// The base the set starts with. Duplicating preserves the source set's
    /// base so the copy inherits the same way.
    private var initialParentID: String? {
        switch self {
        case .create:
            return nil
        case .duplicate(let set), .edit(let set):
            return set.parentID
        }
    }

    /// The base the picker shows when the editor opens. A set whose base no
    /// longer exists shows No Base Set, because it inherits from nothing.
    func initialBaseSelection(in availableBaseSets: [ModSet]) -> String? {
        availableBaseSets.first { $0.id == initialParentID }?.id
    }

    /// The base to save for the picker's selection. An untouched picker keeps
    /// the set's stored base even when that base is missing, so renaming a set
    /// doesn't cut its link to a base that a later undo can bring back.
    func parentID(
        forBaseSelection selectedParentID: String?,
        in availableBaseSets: [ModSet]
    ) -> String? {
        selectedParentID == initialBaseSelection(in: availableBaseSets)
            ? initialParentID
            : selectedParentID
    }

    /// The set being edited, used to exclude it (and its descendants) from the
    /// base picker so a set cannot inherit from itself.
    var editingSetID: String? {
        switch self {
        case .create:
            return nil
        case .duplicate(let set), .edit(let set):
            return set.id
        }
    }
}

struct ModSetNameSheet: View {
    var mode: ModSetEditorMode
    var availableBaseSets: [ModSet]
    var onCancel: () -> Void
    var onCommit: (ModSetDetails) -> Void

    @State private var name: String
    @State private var selectedParentID: String?
    @FocusState private var isNameFocused: Bool

    init(
        mode: ModSetEditorMode,
        availableBaseSets: [ModSet] = [],
        onCancel: @escaping () -> Void,
        onCommit: @escaping (ModSetDetails) -> Void
    ) {
        self.mode = mode
        self.availableBaseSets = availableBaseSets
        self.onCancel = onCancel
        self.onCommit = onCommit
        _name = State(initialValue: mode.initialName)
        _selectedParentID = State(
            initialValue: mode.initialBaseSelection(in: availableBaseSets)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(mode.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            TextField("Name", text: $name)
                .focused($isNameFocused)
                .onSubmit(commit)

            if !availableBaseSets.isEmpty {
                Picker(AppStrings.ModSetEditor.baseSet, selection: $selectedParentID) {
                    Text(AppStrings.ModSetEditor.noBaseSet)
                        .tag(String?.none)
                    ForEach(availableBaseSets) { set in
                        Text(set.name)
                            .tag(String?.some(set.id))
                    }
                }
            }

            HStack {
                Spacer()

                Button(AppStrings.Common.cancel, role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button(mode.actionTitle) {
                    commit()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear {
            isNameFocused = true
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func commit() {
        guard !trimmedName.isEmpty else {
            return
        }

        onCommit(
            ModSetDetails(
                name: trimmedName,
                parentID: mode.parentID(
                    forBaseSelection: selectedParentID,
                    in: availableBaseSets
                )
            )
        )
    }
}
