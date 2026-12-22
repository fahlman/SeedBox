import Foundation

extension ModManagerService {
    func startBisection() -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState) else {
            return commit(nextState)
        }
        guard nextState.bisectionSession == nil else {
            return commit(nextState)
        }

        func tokens(enabled: Bool) -> [String] {
            nextState.mods
                .filter { $0.isEnabled == enabled }
                .map(\.enabledFolderName.normalizedFolderToken)
        }
        guard var session = ModBisection.start(
            enabledTokens: tokens(enabled: true),
            disabledTokens: tokens(enabled: false)
        ) else {
            recordFailure(AppStrings.Status.bisectionNeedsMoreMods, in: &nextState)
            return commit(nextState)
        }

        do {
            // The search turns every mod off sooner or later. Finding out here
            // saves the player a game session.
            try ModLibrary.checkEveryModCanBeTurnedOff(nextState.mods)
            let enabledTokens = prepareTest(in: &session, mods: nextState.mods)
            guard Set(session.testingTokens) != Set(session.candidateTokens) else {
                recordBisectionFinding(
                    AppStrings.Status.bisectionNarrowedToGroup(
                        modNames(for: session.candidateTokens, in: nextState)
                    ),
                    in: &nextState
                )
                return commit(nextState)
            }
            try applyEnabledTokens(enabledTokens, movingOnTo: session, of: session, in: &nextState)
            record(bisectionProgressMessage(for: session), in: &nextState)
            auditBisection(
                summary: nextState.activityMessage,
                details: ["event": "started", "candidates": "\(session.candidateTokens.count)"],
                in: &nextState
            )
            return commit(nextState)
        } catch is SecurityScopedFolderAccessError {
            return commit(nextState)
        } catch {
            AppLog.bisection.error("Bisection step failed: \(error)")
            recordFailure(
                AppStrings.Status.couldNotUpdateBisection(error.localizedDescription),
                in: &nextState
            )
            return commit(nextState)
        }
    }

    /// Narrows the search with the result of the test at `step`. A result for
    /// any other step is ignored: it repeats an answer the search has already
    /// used, and the mods it would judge were never tested.
    func recordBisectionResult(problemOccurred: Bool, forStep step: Int) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState),
              let session = nextState.bisectionSession,
              session.step == step
        else {
            return commit(nextState)
        }

        do {
            switch ModBisection.narrowed(session, problemOccurred: problemOccurred) {
            case .continuing(var narrowedSession):
                let enabledTokens = prepareTest(in: &narrowedSession, mods: nextState.mods)
                // If dependencies force every remaining suspect into the same
                // test, no further test can separate them.
                guard Set(narrowedSession.testingTokens) != Set(narrowedSession.candidateTokens) else {
                    return finishBisection(
                        session,
                        finding: AppStrings.Status.bisectionNarrowedToGroup(
                            modNames(for: narrowedSession.candidateTokens, in: nextState)
                        ),
                        disabledTokens: [],
                        in: nextState
                    )
                }
                try applyEnabledTokens(
                    enabledTokens,
                    movingOnTo: narrowedSession,
                    of: session,
                    in: &nextState
                )
                record(bisectionProgressMessage(for: narrowedSession), in: &nextState)
                auditBisection(
                    summary: nextState.activityMessage,
                    details: [
                        "event": "narrowed",
                        "candidates": "\(narrowedSession.candidateTokens.count)"
                    ],
                    in: &nextState
                )
                return commit(nextState)
            case .identified(let identifiedToken):
                return finishBisection(
                    session,
                    finding: AppStrings.Status.bisectionIdentified(
                        modNames(for: [identifiedToken], in: nextState)
                    ),
                    disabledTokens: [identifiedToken],
                    in: nextState
                )
            case .narrowedTo(let tokens):
                return finishBisection(
                    session,
                    finding: AppStrings.Status.bisectionNarrowedToGroup(
                        modNames(for: tokens, in: nextState)
                    ),
                    disabledTokens: [],
                    in: nextState
                )
            case .cleared:
                return finishBisection(
                    session,
                    finding: AppStrings.Status.bisectionCleared,
                    disabledTokens: [],
                    in: nextState
                )
            }
        } catch is SecurityScopedFolderAccessError {
            return commit(nextState)
        } catch {
            AppLog.bisection.error("Bisection step failed: \(error)")
            recordFailure(
                AppStrings.Status.couldNotUpdateBisection(error.localizedDescription),
                in: &nextState
            )
            return commit(nextState)
        }
    }

    func cancelBisection() -> ModManagerState {
        let nextState = state
        guard let session = nextState.bisectionSession else {
            return commit(nextState)
        }

        return finishBisection(
            session,
            finding: nil,
            disabledTokens: [],
            in: nextState
        )
    }

    /// Restores the original enabled states (minus any tokens that should
    /// stay disabled, such as an identified culprit) and ends the session. If
    /// that fails, the session stays, because it holds the only record of the
    /// original states and the person can try again. `finding` is what the
    /// search learned, or nil when the person cancelled it.
    private func finishBisection(
        _ session: ModBisectionSession,
        finding: String?,
        disabledTokens: [String],
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        // Without the mods, none would be turned back on, and the search would
        // still end.
        guard guardCanManageMods(in: &nextState) else {
            return commit(nextState)
        }
        let restoredTokens = Set(session.originalEnabledTokens).subtracting(disabledTokens)

        do {
            try applyEnabledTokens(restoredTokens, movingOnTo: nil, of: session, in: &nextState)
        } catch {
            AppLog.bisection.error("Bisection step failed: \(error)")
            recordFailure(
                AppStrings.Status.couldNotUpdateBisection(error.localizedDescription),
                in: &nextState
            )
            return commit(nextState)
        }

        if let finding {
            recordBisectionFinding(finding, in: &nextState)
        } else {
            record(AppStrings.Status.bisectionCancelled, in: &nextState)
        }
        auditBisection(
            summary: nextState.activityMessage,
            details: [
                "event": "finished",
                "disabled": disabledTokens.joined(separator: "\n")
            ],
            in: &nextState
        )
        return commit(nextState)
    }

    /// The search window closes when the search ends, so the finding is shown on
    /// its own.
    private func recordBisectionFinding(_ finding: String, in state: inout ModManagerState) {
        record(finding, in: &state)
        state.pendingActionNotice = ActionNotice(
            title: AppStrings.Bisection.title,
            detail: finding
        )
    }

    /// Returns the mods to turn on for the next test: the testing half plus
    /// every required dependency it needs to load. Records which suspects that
    /// includes, so narrowing stays honest when dependencies drag extra
    /// candidates along.
    private func prepareTest(
        in session: inout ModBisectionSession,
        mods installedMods: [ModInfo]
    ) -> Set<String> {
        func mods(for tokens: [String]) -> [ModInfo] {
            let tokens = Set(tokens)
            return installedMods.filter { tokens.contains($0.enabledFolderName.normalizedFolderToken) }
        }
        // Earlier tests have turned mods off, so what is on now doesn't show
        // which copy of a mod was in use.
        let requiredMods = ModDependencyGraph(mods: installedMods).withRequiredMods(
            mods(for: session.testingTokens),
            modIDsInUse: Set(mods(for: session.originalEnabledTokens).map(\.id))
        )
        let enabledTokens = Set(session.testingTokens)
            .union(requiredMods.map(\.enabledFolderName.normalizedFolderToken))
        let candidates = Set(session.candidateTokens)
        session.testingTokens = enabledTokens
            .filter { candidates.contains($0) }
            .sorted()
        return enabledTokens
    }

    /// Renames mod folders so that, of the mods the session started with,
    /// exactly the given tokens are enabled. Then moves the search on to
    /// `nextSession`, or ends it if that is nil.
    ///
    /// The search is the only record of how the mods were, so it is saved as
    /// soon as they are renamed. Saving it after the rescan would lose it if
    /// Seed Box quit in between. It isn't saved before, because an interrupted
    /// rename is undone, and then the folders match the search as it was.
    private func applyEnabledTokens(
        _ enabledTokens: Set<String>,
        movingOnTo nextSession: ModBisectionSession?,
        of session: ModBisectionSession,
        in state: inout ModManagerState
    ) throws {
        let mods = state.mods
        let currentInstall = install(for: state)
        let sessionTokens = Set(session.originalEnabledTokens + session.originalDisabledTokens)
        try performWithFolderAccess(state: &state) {
            _ = try ModLibrary.applyEnabledStates(
                to: mods,
                install: currentInstall,
                shouldEnable: { mod in
                    let token = mod.enabledFolderName.normalizedFolderToken
                    return sessionTokens.contains(token)
                        ? enabledTokens.contains(token)
                        : mod.isEnabled
                }
            )
        }
        state.bisectionSession = nextSession
        stateStore.save(state)
        state = refreshedState(from: state)
    }

    private func modNames(for tokens: [String], in state: ModManagerState) -> String {
        let tokenSet = Set(tokens)
        let names = state.mods
            .filter { tokenSet.contains($0.enabledFolderName.normalizedFolderToken) }
            .map(\.displayName)
        return names.isEmpty ? tokens.joined(separator: ", ") : names.joined(separator: ", ")
    }

    private func bisectionProgressMessage(for session: ModBisectionSession) -> String {
        AppStrings.Status.bisectionProgress(
            step: session.step,
            suspectCount: session.candidateTokens.count
        )
    }

    private func auditBisection(
        summary: String,
        details: [String: String],
        in state: inout ModManagerState
    ) {
        audit(.problemSearch, summary: summary, details: details, in: &state)
    }
}
