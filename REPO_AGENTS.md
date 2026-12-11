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

## Verification and releases

- Use `SeedBox.xcodeproj`, scheme `Seed Box`, and the existing `SeedBoxTests`.
  The documented Swift check is:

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
