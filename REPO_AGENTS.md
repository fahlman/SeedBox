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
  exports them.

### Keeping tests away from the user's data

- Tests use fixture folders, not a real game installation.
- Tests run only in the `Debug Tests` configuration, which both schemes that run
  them select. It starts the empty `TestHostApp` instead of `SeedBoxApp`, and
  its own bundle identifier gives it a separate container and settings. The
  `SEEDBOX_TEST_HOST` compilation condition makes that choice when the app is
  built, and the tests don't compile without it. Don't replace it with a check
  at launch: one that fails would start the real app.
- The host has its own permissions and claims no file types.
  `TestHost.entitlements` leaves out the network and files the user picks, and
  the host's `Info.plist` is generated, so it never competes with the real app
  for `.seedboxset` files.
- When Xcode builds for testing, it can add read-only access to the whole disk
  and a connection to its test services. The sandbox then still stops the host
  from writing outside its container, but not from reading. macOS's own privacy
  protection still applies. Beyond that, only the code keeps tests from reading
  the user's files, through the arguments described below.
- Apart from the compilation condition, bundle identifier, version, display
  name, entitlements, outgoing network setting and `Info.plist`, `Debug Tests`
  has the same settings as `Debug`. Change both together.
- Types that reach outside a test take what they reach as an argument with no
  default, so a test can't fall back to the user's own: the folders Seed Box
  searches and writes in (`AppFolders`), `UserDefaults`, notifications, the
  Trash, the network session and the Spotlight index. Showing files in Finder
  and subscribing to crash reports have no such argument, so tests don't call
  them.
- After a change to the host's settings, entitlements or `Info.plist`, check the
  built app before it first runs. Use `xcodebuild build-for-testing`, then
  `xcodebuild test-without-building` on that same build. Stop unless its bundle
  identifier is `com.fahlsing.SeedBox.TestHost`, its `Info.plist` has no
  `CFBundleDocumentTypes` or `UTExportedTypeDeclarations`, and `codesign -d
  --entitlements - --xml` shows these `com.apple.security` entitlements and no
  others.
  - Required, each `true`:
    - `app-sandbox`, without which nothing confines the tests;
    - `files.bookmarks.app-scope`, which lets tests save bookmarks to their own
      folders;
    - `get-task-allow`, with which Xcode's test runner can attach. A build
      setting adds it, so check that it's there.
  - Allowed when Xcode adds them for a test build, with only these values:
    - `temporary-exception.files.absolute-path.read-only`: `/`, with which
      Xcode's test runner reads its configuration and frameworks;
    - `temporary-exception.mach-lookup.global-name`: `com.apple.testmanagerd`,
      `com.apple.dt.testmanagerd.runner` and `com.apple.coresymbolicationd`.

## Choosing checks

Match the checks to what the change could break, as the shared `AGENTS.md` §4
requires. Before any build or test, pick the smallest check below that runs the
changed code, setting, package or entitlement in the target and configuration
that use it. Reuse earlier results only as §4 allows. Say in the PR what ran, or
that no test ran and why.

**Fast checks: no build, no app launch, no Mac slot.** These are for changes
that touch no app code, nothing users see or do, and no setting that changes
how the app builds or runs:

- Every change: `git fetch origin`, then `git diff --check origin/main...HEAD`,
  with the PR's base branch in place of `main` if it differs. A bare
  `git diff --check` sees only uncommitted edits, so it misses whitespace
  errors in commits.
- Documentation (`README.md`, `CONTRIBUTING.md`, `REPO_AGENTS.md`, `Docs/`,
  release notes): check each fact it states against its source, such as the
  code, the project file, or, for toolchain records, `xcodebuild -version`,
  `swift --version` and `xcrun --sdk macosx --show-sdk-version`. No build or
  test.
- Version and build numbers (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`):
  `plutil -lint SeedBox.xcodeproj/project.pbxproj`, and confirm with `grep`
  that every target configuration except `Debug Tests`, which is never released
  and stays at 0.0.0 (0), has the new value. About shows these numbers, but
  changing only the numbers needs no screen check. A change to how About shows
  them does.
- `Scripts/release-zip.zsh`: `zsh -n Scripts/release-zip.zsh`, which checks
  syntax only. Running the script is a build; see Release script runs below.

**Full test: the documented `xcodebuild test` below.** It builds the `Seed Box`
target in `Debug Tests`, which doesn't link Sparkle, and runs `SeedBoxTests`
inside that app. Run it for:

- Swift code that the `Seed Box` target compiles in `Debug Tests`, which leaves
  out code inside `#if SEEDBOX_DIRECT` and the few lines that start the real
  app, and all Swift code in the `SeedBoxTests` target (`SeedBoxTests/`);
- resources the app loads, such as the string catalog and assets;
- `TestHost.entitlements`;
- settings that `Debug` and `Debug Tests` share, such as the deployment target,
  the Swift language mode, compiler flags and compilation conditions.

**Builds of other configurations.** The full test builds only `Debug Tests`. It
doesn't reach the `Seed Box` target's other configurations, such as `Debug`,
`Release` and the Steam configurations, or the `Seed Box Direct` target's code,
settings, entitlements or packages. It doesn't use `Info.plist` or
`Sandbox.entitlements` either. For a change that reaches only those, build each
affected configuration with its scheme, in place of the full test, and check a
changed `Info.plist` or entitlement in the built app. A
setting only `Release` uses, such as its `CODE_SIGN_ENTITLEMENTS` path, needs a
`Release` build of the `Seed Box` scheme, and code left out by
`SEEDBOX_TEST_HOST` needs a `Debug` build. When a change also reaches `Debug
Tests`, run the full test too. A shared change the full test already covers
needs no extra builds.

For example, code inside `#if SEEDBOX_DIRECT` (such as
`CheckForUpdatesButton.swift`), `DirectDownload.entitlements`, the Sparkle
package and the `Debug Direct` settings need this `Debug Direct` build:

```sh
xcodebuild build -project SeedBox.xcodeproj -scheme "Seed Box Direct" -configuration "Debug Direct" -destination "platform=macOS"
```

Build another configuration the same way, with its scheme and `-configuration`.
These builds compile, link and sign but run no tests. The release script's
checks of each exported app, listed in `Docs/Release.md` › Verification, stay
separate.

**Release script runs.** Only running `Scripts/release-zip.zsh` exercises a
change to what it builds or checks. Its `--skip-notarization` run, plus
`--direct` or `--steam` for those channels, archives, signs and exports a
release build and checks its signature, entitlements and update settings. It
stops before notarization, stapling and both Gatekeeper checks, so only the
release run reaches those. A change confined to the final
ZIP's Gatekeeper check, for example, is covered only by the release. Say in the
PR which run covers the change. Record any changed path that no run has reached
as pending until an authorized run reaches it.

**When builds and tests run.** Builds, tests and release-script runs use the
Mac, so they wait for a scheduled time and never disturb an ACTIVE booking on the
shared-Mac reservation list, which the installed measurements guide names. Checks
that launch the app need more. The tests run inside a build of Seed Box
(`TEST_HOST`), so `xcodebuild test` opens an app. So does running a scheme in
Xcode or opening a built app. Run these only in a slot assigned to that check and
booked ACTIVE for it on that list, with no other ACTIVE booking it would disturb.
The Mac must be unlocked, it must not be overnight, and no pause may apply to the
work. An empty list doesn't grant a slot by itself.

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
  default `ed25519` account, which holds a key shared with other apps. See
  [Keys and signing](#keys-and-signing) for who may create it.
- Keep release versions and build numbers coordinated across channels, preserve
  signing and entitlement boundaries, and verify the exported artifact using
  the release procedure. Release scripts can upload for notarization; invoking
  them is distinct from running ordinary tests.

## Releases

Every release is started by hand, and none is approved yet. The plan and what it
waits for are in #113. Seed Box has one path that can publish it today and two
that are planned:

| Path | How it publishes | Switch |
| --- | --- | --- |
| GitHub download (`Seed Box Direct`) | Someone creates the GitHub release and attaches the ZIP and `appcast.xml`, as `Docs/Release.md` › Publishing a GitHub Release says. Earlier Direct builds use the latest stable release's feed for update checks. | None. Nothing is published unless someone does it. |
| Mac App Store (`Seed Box`), planned | Someone will upload the archive from Xcode's Organizer and submit it for review. Once Apple approves it, App Store Connect releases it by hand, automatically or on a set date, as the version's release option says. The app record doesn't exist yet (#2, #10). | Not set up yet: the version's release option. |
| Steam (`Seed Box Steam`), planned | No upload is set up yet (#92, #94). | Not set up yet. |

- On 2026-12-21, GitHub listed no workflows, workflow runs or repository
  webhooks for Seed Box, so no job there built or published it, and merging to
  `main` or pushing a tag started nothing. Before relying on that during a
  release hold, check again. These count every page of results:

  ```sh
  gh api repos/fahlman/SeedBox/actions/workflows --jq .total_count
  gh api repos/fahlman/SeedBox/actions/runs --jq .total_count
  gh api --paginate repos/fahlman/SeedBox/hooks --jq length
  ```

  Only three zeros mean that still holds. If a command fails or prints anything
  else, look at every workflow, webhook and unfinished run, on every page,
  before relying on a switch. A switch doesn't stop a run that is already past
  it. The counts leave out GitHub Apps, which the repository's Settings page
  lists.
- Once the App Store record exists, also check the version's release option and
  any submission waiting for review or release before relying on a hold. An
  approved version can go on sale with no further step.
- `Scripts/release-zip.zsh` publishes nothing. Without `--skip-notarization`, it
  uploads the app to Apple's notary service.
- An automatic release path needs Ryan's task and a switch that the job reads
  before it publishes, as the shared
  `guides/workflows/dependencies-and-releases.md` says. Add the path and its
  switch to the table in the same change.
- Tag each release `v<major>.<minor>.<patch>` on the released `main` commit. If
  tagging a release candidate, use `v<major>.<minor>.<patch>-rc.<number>`. A
  ruleset stops every pushed tag from being moved or deleted, so check the
  commit before pushing one.

A GitHub or Steam release also needs these from the release Mac's Keychain. #113
says which exist, and lists Ryan's steps for this release. As the shared release
rules say, creating, replacing or restoring any of them needs Ryan's explicit
approval. [Keys and signing](#keys-and-signing) records what Ryan has approved:

| What | Name | If it goes missing |
| --- | --- | --- |
| Developer ID certificate | `Developer ID Application`, team `PUT2KYMV2W`. `security find-identity -v -p codesigning` lists it. | Make a new one in Xcode › Settings › Accounts › Manage Certificates. |
| Notary profile | `seedbox-notary` | Run the `store-credentials` command in `Docs/Release.md` › Prerequisites with a new app-specific password. |
| Sparkle signing key (GitHub only) | Sparkle account `seedbox` | Restore it from the backup in Ryan's password manager. Without a backup, the key must be replaced; see `Docs/Release.md` › Sparkle Signing Key. |

### Keys and signing

Ryan approved both of these for every app on 2026-12-21. The exact words are in
the private record of the Claude cross-project manager, at 23:22:55 and 23:26:10
UTC.

**Creating the Sparkle key.** Seed Box's key is created once, ever. When the
update feature is ready for its first release, an agent may create it without
asking again. Only the session that owns #113, the release record, may do this.

1. **Claim it.** Read all of #113, comment there that you are creating the key,
   then read #113 again. Stop if someone else claimed it first, or if an earlier
   claim has no recorded result. That attempt may have made a key.
2. **Confirm that Seed Box has never had a key.** All of these must be true:
   - #113 lists the key as not created, and nothing there says otherwise.
   - You are on the release Mac, in Ryan's own macOS account, and the login
     Keychain holds the Developer ID certificate above.
   - On current `main`, `SEEDBOX_SPARKLE_PUBLIC_ED_KEY` is empty in both
     `Seed Box Direct` configurations.
   - No commit in the history this copy has gave the setting a value. The first
     command must print `false`: the copy has its full history. The second lists
     every added or removed line that names the setting, including in merges, and
     must end with `History read.`:

     ```sh
     git fetch origin && git rev-parse --is-shallow-repository
     (set -o pipefail; git log --all --full-history -m -p --format= -G'SEEDBOX_SPARKLE_PUBLIC_ED_KEY' | grep -E '^[-+].*SEEDBOX_SPARKLE_PUBLIC_ED_KEY' | sort | uniq -c) && echo "History read."
     ```

     Read every line. One that sets the setting must set it to nothing, as
     `= ""` does, however it is spaced. Lines that only mention it, such as
     documentation, don't count. Stop if any line sets a value or is unclear, or
     if `History read.` is missing: the check failed. This supports the other
     checks but can't prove them: a branch that was deleted, or never fetched,
     isn't in it.
   - This answers that the item could not be found. Never add `-g` or `-w`,
     which show the private key:

     ```sh
     security find-generic-password -s https://sparkle-project.org -a seedbox
     ```

   No single answer is proof, and the Keychain one covers only this Mac and this
   account. Stop if it finds a key or answers anything else, or if any other
   point is false or unclear.
3. **Create it.** Run `generate_keys --account seedbox` as `Docs/Release.md` ›
   Create the key says, with no other option. Without `--account`, it uses the
   key shared with other apps. It worked only if it exits with status 0 and says
   `A key has been generated and saved in your keychain`. If it says
   `A pre-existing signing key was found`, it made nothing, even though it also
   exits with 0: stop.
4. **Record it at once.** Comment on #113 with the date, the Sparkle version, the
   public key, and that the key has no backup yet. Tell Ryan that it needs one,
   and link `Docs/Release.md` › Back up the key.

To stop here means to run nothing more, say on #113 what you saw, without any
secret, and tell Ryan. Never run the command a second time, even after an
interruption. Once a key has been created, a missing key is never a reason to
make another: only Ryan recovers it.

Sign no update with the key until Ryan confirms the backup. That confirmation
doesn't approve signing an update, which needs its own approval.

Never print, export (`-x`), import (`-f`), copy, log or commit the private key,
and never replace, delete or reuse one. Only Ryan exports, backs up or restores
it.

**Signing and notarizing.** An agent may sign Seed Box with the Developer ID
certificate and send it to Apple's notary service without asking, using only the
certificate and notary profile already in the Keychain. Every other release step
and the shared Mac's booking rules still apply.

Neither approval covers publishing, tagging or releasing, signing a Sparkle
update, creating a certificate or notary profile, or a new or changed
entitlement. Only Ryan types a password or answers a Keychain prompt.

## Toolchain and platforms

Settings inspected on 2026-12-15 in `SeedBox.xcodeproj/project.pbxproj`.

- Selected local tools: Xcode 27.3 (`27C47`), Apple Swift 6.4.4
  (`swiftlang-6.4.4.3.6`). These exact versions are not pinned by the project.
- Swift language mode: 6.0 (`SWIFT_VERSION`) for all Swift targets.
- SDK: `SDKROOT = macosx`, with no SDK version pin; the selected macOS SDK is 27.3.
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

> **Exception to "before each release, check the release build on Sequoia":**
> the GitHub release of Seed Box 1.0.0 may go out without that check, on Sequoia
> or on an Intel Mac. Its release notes must say so. Ryan approved this on
> 2026-12-21; his words are in the private record of the SeedBox project
> coordinator, at 02:41:20 UTC on 2026-12-22. It skips no other check and
> approves no release. It ends when 1.0.0 is published.

The selected local tools are a dated snapshot. The other toolchain settings
follow the shared latest-stable policy. Handle upgrades as separate tasks.

### Where the tools are

Checked on 2026-12-21. Ryan does any step that needs a password or a sign-in.

| Tool | Where it is | If it goes missing |
| --- | --- | --- |
| Xcode: `xcodebuild`, `swift`, `git`, `notarytool`, `stapler` and the macOS SDK | `/Applications/Xcode.app`, from the Mac App Store. `xcode-select -p` prints `/Applications/Xcode.app/Contents/Developer`, and `xcrun --find <tool>` prints a tool's path. | Reinstall Xcode from the App Store and open it once. If `xcode-select -p` prints another path, run `sudo xcode-select --switch /Applications/Xcode.app`. |
| GitHub CLI: `gh` | `/opt/local/bin/gh`, from MacPorts, already signed in. | `sudo port install gh`, then `gh auth login`. |
| Sparkle's `generate_appcast`, `generate_keys` and `sign_update`, for GitHub releases only | Nowhere until they are needed. `Docs/Release.md` › Get Sparkle's tools downloads the pinned version into a new temporary folder and sets `$SPARKLE_BIN` to it. | Run those commands again. Never use a copy left by an older build or another app. |
| Everything else the checks and `Scripts/release-zip.zsh` run, such as `zsh`, `plutil`, `PlistBuddy`, `codesign`, `spctl`, `security` and `ditto` | Part of macOS, in `/bin`, `/usr/bin`, `/usr/libexec` and `/usr/sbin`. | Reinstall or update macOS. |

`Package.resolved` in `SeedBox.xcodeproj` pins ZIPFoundation and Sparkle, and
Xcode downloads both when it builds.
