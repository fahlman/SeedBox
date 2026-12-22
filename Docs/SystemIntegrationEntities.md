# System Integration Entities

`SeedBoxEntity` is the one shared vocabulary for Seed Box objects exposed to
macOS system integrations. Spotlight and App Shortcuts use it today. Finder
services, and notifications that open a mod or a Mod Set, would use it if they
are built. A Mod Set keeps the same raw id everywhere. Defined in
`SeedBox/Presentation/SeedBoxEntity.swift`.

## Identity

Every entity has a stable, namespaced `systemIdentifier`:

```
seedbox:<kind>:<rawIdentifier>
```

- `kind` ∈ `mod`, `modSet`, `builtInSmartModSet`, `userSmartModSet`, `destination`
- `rawIdentifier` is the object's natural id (mod/set id, built-in smart-set raw
  value, user smart-set id, or a fixed destination key)

Identifiers are reproducible from state, so reindexing never creates duplicates.
`SeedBoxEntityCatalog.route(forSystemIdentifier:)` maps an identifier back to a
`SeedBoxRoute`; whether the target still exists is the route dispatcher's job
(it returns `.unavailable` for a stale id), so deleted objects fail gracefully.

## Entities

| Kind | rawIdentifier | Route | Default surfaces |
| --- | --- | --- | --- |
| `mod` | mod id | `.mod(id:)` | Spotlight, menu bar |
| `modSet` | set id | `.modSet(id:)` | Spotlight, Shortcuts, menu bar |
| `builtInSmartModSet` | `SmartModSet` raw value | `.smartModSet(_)` | Spotlight, Shortcuts, menu bar |
| `userSmartModSet` | smart-set id | `.userSmartModSet(id:)` | Spotlight, Shortcuts, menu bar |
| `destination` | `problems` / `activity` / `restoreHistory` / `diagnostics` | `.problems` / `.activity` / `.restoreHistory` / `.diagnostics` | menu bar |

Warnings and Errors are represented as built-in Smart Mod Sets (`warnings`,
`errors`), not as separate destinations, since that is how they route.

## Metadata

Each entity carries only safe, user-meaningful display metadata, generated from
current app state without duplicating business logic (it reuses the app's own
titles, symbols, and routes):

- `title`, optional `subtitle`
- `symbolName` (SF Symbol)
- `keywords` (safe search terms — author, version, folder name, etc.)
- `route`
- `surfaces` — where it may be shown (`spotlight`, `shortcuts`, `menuBar`).
  [Consumers](#consumers) says which ones read the catalog.

## Excluded for privacy

Never included as entity data: absolute/private paths, security-scoped
bookmarks, mod contents, config contents, logs, or diagnostics. Mutating actions
reached through any surface still route through the app's existing confirmation
and permission checks.

## Consumers

- **Spotlight** (`SeedBoxSpotlightIndexer`) indexes entities on the `spotlight`
  surface and renders them via `SeedBoxSpotlightIndex`. The view model passes it
  every new state, so the index follows changes with no window open.
- **App Shortcuts** list Smart Mod Sets from the catalog, on the `shortcuts`
  surface. Mod Sets have their own `ModSetEntity`, made from the app's Mod Sets
  with the same raw id, and it opens a set by the same route.
- Opening a Mod Set that isn't in use asks before switching to it, because
  switching turns mods on and off.
- **The menu bar item** (`MenuBarContentView`) doesn't use entities. It shows a
  few fixed commands. The `menuBar` surface marks what it could list.
- **The Mods folder alert** (`ModFolderChangeNotifier`) says only that the folder
  changed. It names no object, so it uses no entity.
- **Not built:** Finder services, and notifications that open a mod or a Mod Set.
  They would build on this model.
