# Seed Box

Seed Box is a native SwiftUI macOS app for managing Stardew Valley mods and
mod sets. It manages the selected Stardew Valley `Mods` folder; it does not
launch the game.

Seed Box is an independent app. It is not affiliated with or endorsed by
ConcernedApe, SMAPI, Nexus Mods, Steam, GOG or Apple.

## Download and Install

1. Download the Seed Box ZIP from the
   [latest release](https://github.com/fahlman/SeedBox/releases/latest).
2. Open the ZIP to unpack **Seed Box Mod Manager**, then drag it to your
   Applications folder.
3. Open it from your Applications folder. Seed Box can't update itself if you
   open it where it was downloaded.
4. When Seed Box asks, choose your Stardew Valley `Mods` folder.

You need macOS Sequoia 15.8.3 or newer. You also need Stardew Valley for Mac
with [SMAPI](https://smapi.io) installed; mods need SMAPI to load, and Seed Box
doesn't install it.

The download updates itself from GitHub. The second time you open it, Seed Box
asks whether to check for new versions automatically. A separate choice in the
same window, off unless you turn it on, lets Seed Box download new versions in
the background and install them when you quit. Otherwise Seed Box shows what's new and installs a
new version only when you agree. You can change both choices later in Settings.
To check at any time, choose **Check for Updates…** in the Seed Box Mod Manager
menu.

Release notes for each version are in [Docs/ReleaseNotes](Docs/ReleaseNotes).

## Current App

- Knows the usual Steam and GOG Stardew Valley `Mods` locations and opens the
  folder picker there.
- Uses a user-selected `Mods` folder with a security-scoped bookmark for
  sandbox-safe access.
- Lists each recognized top-level mod folder as one entry, using the first
  `manifest.json` found inside it. Mods grouped inside one folder appear as a
  single entry.
- Lists mods in a sortable table with state, mod name/version, author, type,
  description, and dependency information.
- Supports search filters such as column-style queries.
- Enables or disables mods by adding or removing a leading period from the mod
  folder name.
- Adds mods from folders or ZIP archives, including archives that contain
  multiple mod folders.
- Previews installs, updates, reinstalls, downgrades, duplicates, and skipped
  items before applying them.
- Archives deleted or replaced mods in searchable Restore History so previous
  versions can be restored or permanently removed. Copies are removed after 30
  days unless that is changed or turned off in Settings.
- Watches the Mods folder and reconciles changes made outside the app.
- Records an audit trail for mod and mod-set actions.
- Checks for SMAPI mod updates through `smapi.io`; users can disable network
  update checks in Settings.
- In the GitHub download only, updates itself with
  [Sparkle](https://sparkle-project.org): it checks GitHub for new versions,
  automatically only with the user's permission. It installs a new version when
  the user agrees. If the user has opted in to automatic installs (off by
  default), it can also download one in the background and install it on quit.
- Lists mods by built-in Library filters, such as Updates Available, Errors, and
  Recently Added.
- Exports or shares a mod set as a `.seedboxset` file, and imports one.
- Opens mods, mod sets, and Library filters from Spotlight, and Problems,
  Activity, Restore History, Diagnostics, mod sets, and Library filters from
  Shortcuts.
- Offers an optional menu bar item, off by default.
- Can read SMAPI's latest log, surface last-session mod problems, and start
  problem-mod bisection.
- Stores local-only MetricKit diagnostic payloads, surfaces recent diagnostics
  in Settings, and exports user-controlled support bundles.
- Includes localized app strings in the string catalog.

## Mod Sets

Seed Box stores mod-set plist files in Application Support, not inside the
Stardew Valley `Mods` folder.

Included mod sets:

- `All`: generated from the installed mod inventory with every mod enabled.
- `None`: generated from the installed mod inventory with every mod disabled.
- `Default`: included baseline set.

Included sets cannot be edited, renamed, or deleted. User-created sets can be
created, duplicated, renamed, deleted, and updated in real time while active.
When a user-created set is active, mod state changes are saved back to that set.

A user-created set can have a base set. It then follows its base's choices
except where it makes its own. The base can be chosen when the set is created or
duplicated and changed or removed later with Edit Mod Set. Changing the base
keeps every installed mod on or off as it is. Deleting a base also leaves the
sets that used it with the same mods on and off.

Applying a set updates the physical mod folders in the selected `Mods` folder.

## Dependency Handling

Seed Box uses dependency data declared in each mod's `manifest.json`.

- Missing required and optional dependencies are surfaced in the UI.
- Disabling a mod can warn when another enabled mod depends on it.
- Enabling a mod can warn when its required dependencies are missing, disabled,
  or too old.
- Applying a mod set can warn when the set would create dependency problems.

Seed Box does not maintain custom compatibility rules for mods that omit or
misdeclare dependency metadata.

## Storage

In a sandboxed build, Application Support resolves inside the app container.
Seed Box stores:

- mod-set plists in `Application Support/Seed Box/Mod Sets`
- archived deleted/replaced mods in `Application Support/Seed Box/Archived Mods`
- the audit log at `Application Support/Seed Box/Audit Log.plist`
- MetricKit diagnostic payloads in `Application Support/Seed Box/Diagnostics`
- saved searches in `Application Support/Seed Box/Smart Mod Sets.plist`
- a record of each folder move while it runs, in
  `Application Support/Seed Box/File Transactions`, so an interrupted move can be
  undone
- a saved-search file, Activity log or folder-move record it couldn't read, kept in
  `Application Support/Seed Box/Recovered Data`

The selected Stardew Valley `Mods` folder remains the only place Seed Box puts
active mods.

## Sandbox

The App Store candidate and the GitHub download are sandboxed and use:

- app-scoped security bookmarks
- user-selected read/write file access
- network client access for optional SMAPI update checks and, in the GitHub
  download, checks for new versions of Seed Box itself

The GitHub download also has a temporary exception that lets it reach only
Sparkle's two installer services, which install its updates.

The user must choose the Stardew Valley `Mods` folder before Seed Box can manage
mods there. Seed Box does not request direct Downloads folder access; imports
use user-selected file access instead.

## Project Layout

- `SeedBox/App`: app entry point, window scene, commands
- `SeedBox/Core`: domain models and mod library logic
- `SeedBox/Localization`: string accessors
- `SeedBox/Presentation`: view model, presentation state, command context
- `SeedBox/Services`: file access, mod manager service, audit, monitoring
- `SeedBox/State`: persisted preferences and app state
- `SeedBox/Views`: SwiftUI views
- `SeedBox/Resources`: string catalog and resources
- `SeedBoxTests`: unit tests

## Requirements

Runtime:

- macOS Sequoia 15.8.3 or newer
- Stardew Valley for macOS with [SMAPI](https://smapi.io) installed

Development:

- Xcode 27.3 or newer
- Swift 6

## Build And Test

Open `SeedBox.xcodeproj` in Xcode and run the **Seed Box** scheme for the
sandboxed App Store candidate, **Seed Box Direct** for the GitHub download, or
**Seed Box Steam** for the Steam-compatible build.

Command-line verification:

```sh
xcodebuild test -project SeedBox.xcodeproj -scheme "Seed Box" -destination "platform=macOS"
```

Local builds use the project signing settings. Public distribution is planned
around one codebase with separate GitHub-download, App Store-candidate and Steam
release builds.
The App Store candidate should stay the full product unless a confirmed review
or policy blocker requires a channel-specific decision.

## Development Workflow

Seed Box uses feature branches and pull requests for meaningful changes. Keep
`main` stable, avoid a permanent `develop` branch, and squash merge completed
pull requests.

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Release

Seed Box keeps one codebase and three release builds: the sandboxed,
self-updating GitHub download (**Seed Box Direct**), a sandboxed Mac App Store
candidate, and a non-sandboxed Steam-compatible Developer ID build.

See [Docs/Release.md](Docs/Release.md).

Store-specific release validation is tracked in
[Docs/StoreFeatureMatrix.md](Docs/StoreFeatureMatrix.md) and GitHub issues
labeled `store-readiness`.

## Roadmap

Planned release work and larger feature ideas live in [ROADMAP.md](ROADMAP.md).

## Third-Party Notices

Open-source dependency notices live in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
