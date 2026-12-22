import AppKit
import SwiftUI

/// Guides the halve-and-test search for a problem mod across game launches.
struct BisectionSheet: View {
    var session: ModBisectionSession
    var mods: [ModInfo]
    var activityStatus: StatusEvent?
    var reportResult: (Bool) -> Void
    var cancel: () -> Void

    private var presentation: ModBisectionPresentation {
        ModBisectionPresentation(session: session, mods: mods)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(AppStrings.Bisection.title)
                .font(.title3)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)

            Text(presentation.stepSummary)
            .fontWeight(.medium)

            labeledSection(
                title: AppStrings.Bisection.next,
                systemImage: "arrow.right.circle",
                text: presentation.nextAction
            )

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Label(AppStrings.Bisection.currentTest, systemImage: "slider.horizontal.3")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        modList(
                            title: AppStrings.Bisection.enabledForTest,
                            systemImage: "checkmark.circle.fill",
                            names: presentation.enabledForTestNames,
                            tint: .green
                        )

                        modList(
                            title: AppStrings.Bisection.disabledForTest,
                            systemImage: "pause.circle.fill",
                            names: presentation.disabledForTestNames,
                            tint: .orange
                        )

                        modList(
                            title: AppStrings.Bisection.remainingSuspects,
                            systemImage: "questionmark.circle.fill",
                            names: presentation.remainingSuspectNames,
                            tint: .blue
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 240)
            }

            Divider()

            labeledSection(
                title: AppStrings.Bisection.howThisEnds,
                systemImage: "flag.checkered",
                text: presentation.endingExplanation
            )

            labeledSection(
                title: AppStrings.Bisection.safety,
                systemImage: "arrow.uturn.backward.circle",
                text: presentation.safetyNote
            )

            if let activityStatus, activityStatus.severity == .error {
                Label(activityStatus.message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button(role: .cancel) {
                    cancel()
                } label: {
                    Text(AppStrings.Bisection.cancelSearch)
                }

                Spacer()

                Button {
                    report(problemOccurred: false)
                } label: {
                    Label(AppStrings.Bisection.problemGone, systemImage: "checkmark.circle")
                }

                Button {
                    report(problemOccurred: true)
                } label: {
                    Label(AppStrings.Bisection.problemStillHappens, systemImage: "exclamationmark.triangle")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(minWidth: 560)
        .onChange(of: session.step) {
            announceNextTest()
        }
    }

    /// The next test replaces the last one while VoiceOver is still at the button
    /// that was pressed, so nothing else would say that anything changed.
    private func announceNextTest() {
        var announcement = AttributedString(presentation.stepSummary)
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }

    /// The next test appears under the same buttons, so the second click of a
    /// double-click or a held Return key would answer a test nobody ran.
    private func report(problemOccurred: Bool) {
        guard !isRepeatedPress else {
            return
        }
        reportResult(problemOccurred)
    }

    /// SwiftUI has nothing like `NSButton.ignoresMultiClick`, so this reads the
    /// event that pressed the button.
    private var isRepeatedPress: Bool {
        guard let event = NSApplication.shared.currentEvent else {
            return false
        }
        switch event.type {
        case .leftMouseDown, .leftMouseUp:
            return event.clickCount > 1
        case .keyDown:
            return event.isARepeat
        default:
            return false
        }
    }

    private func labeledSection(
        title: String,
        systemImage: String,
        text: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func modList(
        title: String,
        systemImage: String,
        names: [String],
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
                .accessibilityAddTraits(.isHeader)

            if names.isEmpty {
                Text(AppStrings.Bisection.noMods)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
    }
}
