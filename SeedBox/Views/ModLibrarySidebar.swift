import AppKit
import SwiftUI

/// A click applies a Mod Set. The keyboard only highlights it, because the arrow
/// keys pass other sets on the way, and Space applies it.
struct ModLibrarySidebar: View {
    var presentationState: ModManagerPresentationState
    var selectItem: (ModLibrarySelection) -> Void
    var highlightItem: (ModLibrarySelection) -> Void
    var applyHighlightedSet: () -> Void
    var stopHighlighting: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        List(selection: selectedItemBinding) {
            Section(AppStrings.Library.library) {
                ForEach(presentationState.builtInSmartModSetItems) { item in
                    sidebarRow(for: item)
                }
            }

            if !presentationState.userSmartModSetItems.isEmpty {
                Section(AppStrings.Library.savedSearches) {
                    ForEach(presentationState.userSmartModSetItems) { item in
                        sidebarRow(for: item)
                    }
                }
            }

            Section(AppStrings.Help.modSetsTitle) {
                ForEach(presentationState.modSetItems) { item in
                    sidebarRow(for: item)
                }
            }
        }
        .listStyle(.sidebar)
        .focused($isFocused)
        .onChange(of: isFocused) {
            if !isFocused {
                stopHighlighting()
            }
        }
        .onSpaceKey {
            guard presentationState.highlightedSet != nil else {
                return .ignored
            }
            applyHighlightedSet()
            return .handled
        }
        .safeAreaInset(edge: .bottom) {
            if let highlightedSet = presentationState.highlightedSet {
                Text(AppStrings.Library.pressSpaceToApply(highlightedSet.name))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle(AppStrings.Library.library)
        .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 280)
    }

    private func sidebarRow(for item: ModLibraryItem) -> some View {
        Label {
            HStack(spacing: 4) {
                Text(item.title)
                if let baseSetName = item.inheritsFromName {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(AppStrings.Library.inheritsFrom(baseSetName))
                }
            }
        } icon: {
            Image(systemName: item.systemImage)
        }
        .badge(item.count)
        .accessibilityHint(spaceHint(for: item))
        .tag(item.selection)
    }

    private func spaceHint(for item: ModLibraryItem) -> String {
        guard let highlightedSet = presentationState.highlightedSet,
              item.selection == .modSet(highlightedSet.id)
        else {
            return ""
        }
        return AppStrings.Library.pressSpaceToApply(highlightedSet.name)
    }

    /// SwiftUI doesn't say what changed a selection, so this reads the event.
    private var isUsingKeyboard: Bool {
        NSApplication.shared.currentEvent?.type == .keyDown
    }

    private var selectedItemBinding: Binding<ModLibrarySelection?> {
        Binding(
            get: {
                presentationState.sidebarSelection
            },
            set: { newSelection in
                guard let newSelection else {
                    return
                }
                if isUsingKeyboard {
                    highlightItem(newSelection)
                } else {
                    selectItem(newSelection)
                }
            }
        )
    }
}
