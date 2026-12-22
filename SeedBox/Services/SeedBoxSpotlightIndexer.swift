@preconcurrency import CoreSpotlight
import Foundation

@MainActor
protocol SeedBoxSearchIndexing: AnyObject {
    func deleteSeedBoxItems() async throws
    func index(_ entities: [SeedBoxEntity]) async throws
}

@MainActor
final class CoreSpotlightSearchIndex: SeedBoxSearchIndexing {
    private let index: CSSearchableIndex

    init(index: CSSearchableIndex) {
        self.index = index
    }

    func deleteSeedBoxItems() async throws {
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, any Error>) in
            index.deleteSearchableItems(
                withDomainIdentifiers: [SeedBoxSpotlightIndex.domainIdentifier]
            ) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func index(_ entities: [SeedBoxEntity]) async throws {
        let items = SeedBoxSpotlightIndex.searchableItems(for: entities)
        guard !items.isEmpty else {
            return
        }

        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, any Error>) in
            index.indexSearchableItems(items) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

/// Keeps the Core Spotlight index in sync with the local library.
///
/// The view model passes it every new state, so results stay current while the
/// main window is closed. Only a change to something searchable reaches the
/// index.
///
/// Requests are coalesced and executed serially. This matters because a full
/// refresh has two asynchronous phases (delete, then index); allowing refreshes
/// to overlap can let an older delete erase a newer index.
@MainActor
final class SeedBoxSpotlightIndexer {
    private let searchIndex: any SeedBoxSearchIndexing
    /// What the index holds once the worker is done, or nil when that isn't
    /// known: before the first update, and after one that failed.
    private var latestEntities: [SeedBoxEntity]?
    private var pendingEntities: [SeedBoxEntity]?
    private var worker: Task<Void, Never>?

    init(searchIndex: any SeedBoxSearchIndexing) {
        self.searchIndex = searchIndex
    }

    func update(from state: ModManagerState) {
        guard
            let entities = Self.searchableEntities(in: state),
            entities != latestEntities
        else {
            return
        }

        reindex(entities)
    }

    /// Nil while the mods aren't loaded, which leaves the index as it is.
    /// Otherwise every launch, and every failed read, would empty it.
    private static func searchableEntities(in state: ModManagerState) -> [SeedBoxEntity]? {
        guard state.hasSavedFolderAccess else {
            return []
        }
        guard state.hasLoadedMods else {
            return nil
        }
        return SeedBoxEntityCatalog.entities(from: state, on: .spotlight)
    }

    func reindex(_ entities: [SeedBoxEntity]) {
        latestEntities = entities
        pendingEntities = entities
        guard worker == nil else {
            return
        }

        worker = Task { [weak self] in
            await self?.drainRequests()
        }
    }

    func waitUntilIdle() async {
        while let worker {
            await worker.value
        }
    }

    private func drainRequests() async {
        while let entities = pendingEntities {
            pendingEntities = nil

            do {
                try await searchIndex.deleteSeedBoxItems()
            } catch {
                AppLog.spotlight.error("Could not clear the Seed Box Spotlight index: \(error)")
                tryAgainWithNextState()
                continue
            }

            // A newer snapshot arrived while deletion was running. Skip
            // indexing the obsolete one and immediately process the latest.
            guard pendingEntities == nil, !entities.isEmpty else {
                continue
            }

            do {
                try await searchIndex.index(entities)
            } catch {
                AppLog.spotlight.error("Could not update the Seed Box Spotlight index: \(error)")
                tryAgainWithNextState()
            }
        }

        worker = nil
    }

    private func tryAgainWithNextState() {
        if pendingEntities == nil {
            latestEntities = nil
        }
    }
}
