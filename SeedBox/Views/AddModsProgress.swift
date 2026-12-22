import SwiftUI

/// Says in the toolbar that Seed Box is checking or adding mods.
struct AddModsProgress: View {
    /// Work that ends sooner than this shows nothing, so small mods don't make
    /// the toolbar flicker.
    static let delay = Duration.milliseconds(500)

    var activity: AddModsActivity

    var body: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.small)
            Text(activity.title)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity.title)
        .onAppear {
            AccessibilityNotification.Announcement(activity.title).post()
        }
    }
}
