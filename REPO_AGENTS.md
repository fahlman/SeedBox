# Seed Box — Repository Instructions

Read the shared `AGENTS.md` first, then `README.md` and `CONTRIBUTING.md`.

## Product and architecture

- Seed Box manages Stardew Valley mods and mod sets; it does not launch the game.
- `SeedBox/Core` owns domain and library logic; `Services` owns filesystem
  access and monitoring; `Presentation` and `Views` present that state.
  `State` holds preferences; `Resources` holds the string catalog.
- The user-selected Mods folder is the only active mod location. Preserve
  security-scoped access, preview-before-apply behavior, Restore History, and
  the audit trail for installs, updates, replacement, and removal.
- Enable or disable a mod through its folder name. Derive dependencies from
  `manifest.json`; do not invent compatibility rules for undeclared dependencies.
- Store mod-set plists and archived mods in Application Support, not the Mods
  folder. Included All, None, and Default sets cannot be edited, renamed, or
  deleted. Active user-created sets track user changes.
- Network update checks are optional; diagnostics remain local unless the user
  exports them. Tests should use fixture folders, not a real game installation.

## Choosing checks

Match the checks to what the change could break, as the shared `AGENTS.md` §4
requires. Before any build or test, pick the smallest check below that would
catch a mistake in this change. Reuse a passing result for the same commit and
settings, and don't rerun a passing check. Say in the PR what ran, or that no
test ran and why.

**Fast checks: no build, no app launch, no Mac booking.** These are for changes
that touch no app code, nothing users see or do, and no setting that changes
how the app builds or runs:

- Every change: `git diff --check`.
- Documentation (`README.md`, `CONTRIBUTING.md`, `REPO_AGENTS.md`, `Docs/`,
  release notes): check each fact it states against its source, such as the
  code, the project file, or, for toolchain records, `xcodebuild -version`,
  `swift --version` and `xcrun --sdk macosx --show-sdk-version`. No build or
  test.
- Version and build numbers (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`):
  `plutil -lint SeedBox.xcodeproj/project.pbxproj`, and confirm with `grep`
  that every target configuration has the new value.
- `Scripts/release-zip.zsh`: `zsh -n Scripts/release-zip.zsh`, which checks
  syntax only. Nothing faster checks the script's logic. A change to what the
  script builds or checks is exercised only by running it:
  `Scripts/release-zip.zsh --skip-notarization`, plus `--direct` or `--steam`
  for those channels, or the release itself. Either one archives and signs a
  release build without launching the app. Say in the PR which run covers the
  change.

**Full test: the documented `xcodebuild test` below.** Run it for:

- Swift code in `SeedBox/` or `SeedBoxTests/`;
- resources the app loads, such as the string catalog, `Info.plist` and assets;
- entitlements;
- project or scheme settings that change how the app builds or runs, such as
  the deployment target, the Swift language mode, compiler flags, compilation
  conditions, and Swift packages or their versions.

The `Seed Box` scheme doesn't compile code inside `#if SEEDBOX_DIRECT`. When a
change touches that code, also build the GitHub download in its own
configuration:

```sh
xcodebuild build -project SeedBox.xcodeproj -scheme "Seed Box Direct" -configuration "Debug Direct" -destination "platform=macOS"
```

**Checks that launch the app.** The tests run inside Seed Box itself
(`TEST_HOST` is the app), so `xcodebuild test` opens the app. So does running a
scheme in Xcode or opening a built app. Run these only while the Mac is
unlocked, not overnight, and with nothing ACTIVE on fahlman/AgentGuidelines#22.
`xcodebuild build` and the release script don't launch the app. They still
follow the shared-Mac rules for builds.

**Screen checks.** Seed Box has no UI tests. When a change alters what users see
or do, someone tries it in the running app, which launches it (see above). The
PR says what to try and includes screenshots of visible changes. Run UI checks,
app launches, repeat runs or fault-injection runs only when the change touches
that behavior.

## Verification and releases

- Use `SeedBox.xcodeproj`, scheme `Seed Box`, and the existing `SeedBoxTests`.
  The documented Swift check, the full test, is below. Run it when
  [Choosing checks](#choosing-checks) calls for it, not on every commit:

  ```sh
  xcodebuild test -project SeedBox.xcodeproj -scheme "Seed Box" -destination "platform=macOS"
  ```

- Squash-merge completed work into `main`; there is no permanent develop branch.
- Read `Docs/Release.md` and `Docs/StoreFeatureMatrix.md` for distribution work.
  `Seed Box` is the sandboxed App Store candidate; `Seed Box Steam` uses the same
  code with Steam-compatible signing; `Seed Box Direct` is the sandboxed GitHub
  download, a separate target that shares every source file. Keep the full
  product in all three unless a confirmed blocker warrants an authorized
  difference.
- Only `Seed Box Direct` links Sparkle and updates itself. Its updater code is
  compiled under `SEEDBOX_DIRECT`, and it builds only with its own `Debug Direct`
  and `Release Direct` configurations so its app never shares a build folder
  with the App Store app. The App Store and Steam builds must never
  contain Sparkle; the release script checks this. `DirectDownload.entitlements`
  must match `Sandbox.entitlements` except for Sparkle's documented installer
  mach-lookup exception.
- Sign Seed Box updates only with its own Sparkle key, Keychain account
  `seedbox`; pass `--account seedbox` to every Sparkle key tool. Never use the
  default `ed25519` account, which holds a key shared with other apps. Only Ryan
  creates or exports the private key.
- Keep release versions and build numbers coordinated across channels, preserve
  signing and entitlement boundaries, and verify the exported artifact using
  the release procedure. Release scripts can upload for notarization; invoking
  them is distinct from running ordinary tests.

## Toolchain and platforms

Settings inspected on 2026-12-07 in `SeedBox.xcodeproj/project.pbxproj`.

- Selected local tools: Xcode 27.2 (`27B52`), Apple Swift 6.4.2
  (`swiftlang-6.4.2.1.9`). These exact versions are not pinned by the project.
- Swift language mode: 6.0 (`SWIFT_VERSION`) for all Swift targets.
- SDK: `SDKROOT = macosx`, with no SDK version pin; the selected macOS SDK is 27.2.
- Deployment targets: macOS 15.8.3 for the app and tests, including Steam and
  Direct configurations.
- Architectures: release builds are universal (`arm64` and `x86_64`).

### Minimum macOS exception

Seed Box supports macOS Sequoia 15.8.3 and later. On 2026-12-07, Ryan chose
this minimum instead of the newest macOS release that the shared rules require.
Stardew Valley and SMAPI don't need a recent macOS, so a newer major version
would lock out players whose game and mods already work. Sequoia users are
expected to keep their Macs updated, so the minimum is Sequoia's latest update
as of that date (released 2026-11-09). Change the minimum only with Ryan's
decision.

Sequoia still runs on Intel Macs, so release builds keep the `x86_64` slice.
Development machines run the newest macOS on Apple silicon, so automated tests
cover neither Sequoia nor Intel. Before each release, check the release build
on macOS Sequoia 15.8.3, on an Intel Mac where possible.

The selected local tools are a dated snapshot. The other toolchain settings
follow the shared latest-stable policy. Handle upgrades as separate tasks.
