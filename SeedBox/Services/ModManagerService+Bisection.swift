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
                showBisectionEnd(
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

    func recordBisectionResult(problemOccurred: Bool) -> ModManagerState {
        var nextState = state
        guard guardCanManageMods(in: &nextState),
              let session = nextState.bisectionSession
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
                        notice: AppStrings.Status.bisectionNarrowedToGroup(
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
                    notice: AppStrings.Status.bisectionIdentified(
                        modNames(for: [identifiedToken], in: nextState)
                    ),
                    disabledTokens: [identifiedToken],
                    in: nextState
                )
            case .narrowedTo(let tokens):
                return finishBisection(
                    session,
                    notice: AppStrings.Status.bisectionNarrowedToGroup(
                        modNames(for: tokens, in: nextState)
                    ),
                    disabledTokens: [],
                    in: nextState
                )
            case .cleared:
                return finishBisection(
                    session,
                    notice: AppStrings.Status.bisectionCleared,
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
            notice: nil,
            disabledTokens: [],
            in: nextState
        )
    }

    /// The search as it goes on in a copy of the folder it started in, or nil if
    /// the folder isn't one. The mods there are as the last test left them.
    func bisectionSession(continuingInCopyAt folderURL: URL, in state: ModManagerState) -> ModBisectionSession? {
        guard var session = state.bisectionSession,
              session.folderIdentity?.matchesFile(at: folderURL) != true,
              holdsMods(asLeftBy: session, at: folderURL)
        else {
            return nil
        }
        session.folderIdentity = SourceFileIdentity(url: folderURL)
        return session
    }

    /// Puts the mods back before another Mods folder is chosen, because the
    /// search's record is about the mods in the folder it started in. Ends the
    /// search, unless it goes on in the new folder or that is the same folder,
    /// at its old place or a new one.
    ///
    /// Returns whether the new folder can be used.
    func endBisection(
        beforeChoosing folderURL: URL,
        continuesInCopy: Bool,
        in state: inout ModManagerState
    ) -> Bool {
        guard let session = state.bisectionSession else {
            return true
        }

        let currentInstall = install(for: state)
        var accessState = state
        let currentFolder = withFolderAccess(state: &accessState) {
            SourceFileIdentity(url: currentInstall.modDirectoryURL.resolvingSymlinksInPath())
        } ?? nil
        guard session.folderIdentity?.matchesFile(at: folderURL) != true,
              currentFolder?.matchesFile(at: folderURL) != true
        else {
            return true
        }

        // The mods can't be put back in a folder that is gone, or that is there
        // but can't be read. Waiting for that would keep every other folder out.
        let canReadMods = withFolderAccess(state: &accessState) {
            (try? ModLibrary.scan(install: currentInstall)) != nil
        } ?? false
        if continuesInCopy {
            return !canReadMods || putModsBack(after: session, in: &state)
        }
        guard !canReadMods else {
            state = finishBisection(
                session,
                notice: AppStrings.Status.bisectionCancelled,
                disabledTokens: [],
                in: state
            )
            return state.bisectionSession == nil
        }

        state.bisectionSession = nil
        showBisectionEnd(AppStrings.Status.bisectionFolderUnreachable, in: &state)
        auditBisection(
            summary: state.activityMessage,
            details: [
                "event": "folder_unreachable",
                "enabled_before": session.originalEnabledTokens.joined(separator: "\n")
            ],
            in: &state
        )
        return true
    }

    /// Whether a folder holds every mod of the search, on and off as the current
    /// test has them. Then it is a copy of the folder the search started in.
    private func holdsMods(asLeftBy session: ModBisectionSession, at folderURL: URL) -> Bool {
        let folder = folders.install(modsDirectoryPath: folderURL.path)
        guard let mods = try? ModLibrary.scan(install: folder) else {
            return false
        }

        let sessionTokens = Set(session.originalEnabledTokens + session.originalDisabledTokens)
        var testedSession = session
        let enabledTokens = prepareTest(in: &testedSession, mods: mods)
        let shouldBeOn = enabledStates(testing: enabledTokens, of: session, mods: mods)
        return sessionTokens.isSubset(of: mods.map(\.enabledFolderName.normalizedFolderToken))
            && mods.allSatisfy { $0.isEnabled == shouldBeOn($0) }
    }

    /// Restores the original enabled states (minus any tokens that should stay
    /// disabled, such as an identified culprit). The session is then no longer
    /// needed. If this fails it stays, because it holds the only record of the
    /// original states and the person can try again.
    private func putModsBack(
        after session: ModBisectionSession,
        except disabledTokens: [String] = [],
        in state: inout ModManagerState
    ) -> Bool {
        // Without the mods, none would be turned back on, and the search would
        // still end.
        guard guardCanManageMods(in: &state) else {
            return false
        }
        let restoredTokens = Set(session.originalEnabledTokens).subtracting(disabledTokens)

        do {
            try applyEnabledTokens(restoredTokens, movingOnTo: nil, of: session, in: &state)
            return true
        } catch {
            AppLog.bisection.error("Bisection step failed: \(error)")
            recordFailure(
                AppStrings.Status.couldNotUpdateBisection(error.localizedDescription),
                in: &state
            )
            return false
        }
    }

    /// Puts the mods back and ends the session. `notice` is what the person is
    /// shown about how it ended, or nil when they cancelled it themselves.
    private func finishBisection(
        _ session: ModBisectionSession,
        notice: String?,
        disabledTokens: [String],
        in state: ModManagerState
    ) -> ModManagerState {
        var nextState = state
        guard putModsBack(after: session, except: disabledTokens, in: &nextState) else {
            return commit(nextState)
        }

        if let notice {
            showBisectionEnd(notice, in: &nextState)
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

    /// The search window closes when the search ends, so how it ended is shown
    /// on its own.
    private func showBisectionEnd(_ message: String, in state: inout ModManagerState) {
        record(message, in: &state)
        state.pendingActionNotice = ActionNotice(
            title: AppStrings.Bisection.title,
            detail: message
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

    /// Tells whether a mod is on in a test where, of the mods the session started
    /// with, exactly the given tokens are on. Every other mod stays as it is.
    private func enabledStates(
        testing enabledTokens: Set<String>,
        of session: ModBisectionSession,
        mods: [ModInfo]
    ) -> (ModInfo) -> Bool {
        let sessionTokens = Set(session.originalEnabledTokens + session.originalDisabledTokens)
        // The search never tests a mod that was off when it started. If someone
        // added a newer copy of it since, that one stays on: the older copy has the
        // name it would need, and then nothing could end the search.
        let tokensOff = Set(mods.filter { !$0.isEnabled }.map(\.enabledFolderName.normalizedFolderToken))
        let tokensLeftAlone = tokensOff.intersection(session.originalDisabledTokens)
        return { mod in
            let token = mod.enabledFolderName.normalizedFolderToken
            guard sessionTokens.contains(token) else {
                return mod.isEnabled
            }
            return enabledTokens.contains(token)
                || (mod.isEnabled && tokensLeftAlone.contains(token))
        }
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
        let folderIdentity = try performWithFolderAccess(state: &state) {
            _ = try ModLibrary.applyEnabledStates(
                to: mods,
                install: currentInstall,
                shouldEnable: enabledStates(testing: enabledTokens, of: session, mods: mods)
            )
            return SourceFileIdentity(url: currentInstall.modDirectoryURL.resolvingSymlinksInPath())
        }
        state.bisectionSession = nextSession
        state.bisectionSession?.folderIdentity = folderIdentity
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
