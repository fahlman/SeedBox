# Release Process

Seed Box uses one codebase with three release builds:

- **Mac App Store candidate** (`Seed Box` scheme): sandboxed. The App Store
  delivers its updates.
- **Steam** (`Seed Box Steam` scheme): the same target with Steam-compatible
  signing settings and no App Sandbox entitlement. Steam delivers its updates.
- **GitHub direct download** (`Seed Box Direct` scheme): a separate target that
  shares every source file, stays sandboxed, and is the only build that links
  Sparkle so it can update itself from GitHub Releases. The App Store forbids
  self-updating apps, and Steam updates its own installs, so neither of those
  builds may contain Sparkle. It builds with its own `Debug Direct` and
  `Release Direct` configurations. All three builds produce an app with the
  same name, so the separate configurations keep the direct download's app,
  with Sparkle inside, out of the folder the App Store build uses.

Seed Box's release path is built on Apple's native distribution tools:

- Xcode Organizer and App Store Connect for Mac App Store uploads.
- Xcode Organizer for first-time account, certificate, and distribution checks.
- `xcodebuild archive` and `xcodebuild -exportArchive` for repeatable Developer
  ID packaging of the GitHub and Steam builds.
- `notarytool`, `stapler`, and `spctl` for GitHub and Steam notarization,
  ticket stapling, and Gatekeeper assessment.

Sparkle, the GitHub build's updater, is the one non-Apple piece: Apple
provides no update mechanism for apps distributed outside the App Store.

The Developer ID release script keeps the GitHub and Steam flows repeatable. It
lets Xcode sign the app bundle, Swift runtime, SwiftPM frameworks, and
entitlements before submitting the exported app to Apple's notary service.

## Release Principle

Seed Box should submit the full App Store candidate unless there is a clear,
confirmed policy blocker. Do not remove features from the App Store build based
only on guessed review outcomes. If App Review rejects a required full-product
feature, record the exact objection and decide whether the App Store build can
remain a full-quality product or whether Steam/direct distribution is the better
channel.

## Versioning Discipline

Seed Box uses one public version and one monotonically increasing build number
across all distribution channels.

- `MARKETING_VERSION` is the public app version. Use semantic versioning in the
  form `major.minor.patch`.
- `CURRENT_PROJECT_VERSION` is the build number. Use a whole number and increase
  it for every App Store upload, Steam release candidate, notarized ZIP, or
  other build handed to someone outside local development.
- The App Store-candidate build and Steam build for the same product release use
  the same `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`. Channel differences
  belong in schemes, build configurations, entitlements, signing, packaging, and
  store metadata, not in the version number.
- Never reuse the same `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` pair for
  two different release artifacts.

Before archiving for release, the person making the release updates
`MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `Version.xcconfig`, which
every channel uses. `Debug Tests`, which only hosts the tests, keeps its own.
The version bump should be its own commit or an
obvious part of the release-preparation commit. Sparkle compares
`CURRENT_PROJECT_VERSION` (`CFBundleVersion`) to decide whether a GitHub
download is out of date, so it must increase with every published direct
download.

App Store Connect versions map directly to `MARKETING_VERSION`. Final Git tags
use `v<MARKETING_VERSION>` and point at the commit used for the public release.
For example, App Store version `1.0.0` uses tag `v1.0.0`. Do not move final
release tags after publishing them. If release-candidate tags are useful before
the public release, use `v<MARKETING_VERSION>-rc.<number>`; those tags do not
represent App Store Connect versions.

## Prerequisites

- Apple Developer Program membership for team `PUT2KYMV2W`.
- Xcode signed in to the Apple ID that can use that team.
- An App Store Connect app record before the first Mac App Store upload.
- A valid **Developer ID Application** certificate for Steam and GitHub
  direct-download builds.
- A `notarytool` Keychain profile for Steam and GitHub direct-download
  notarization.
- A Sparkle EdDSA signing key for GitHub direct-download updates. See
  [Sparkle Signing Key](#sparkle-signing-key).

Create the local notary profile once:

```sh
xcrun notarytool store-credentials seedbox-notary \
  --apple-id "you@example.com" \
  --team-id PUT2KYMV2W
```

`notarytool` securely prompts for the app-specific password and stores the
credentials in Keychain. The release script accepts only the saved profile
name; it never accepts a password or private key through an argument or
environment variable. Keep exported certificates and keychain files outside
the repository.

### Sparkle Signing Key

Sparkle accepts a GitHub update only if it is signed with the private key that
matches the public key built into the installed app. Seed Box has its own key,
kept in the login Keychain under the Sparkle account `seedbox`. Ryan decided on
2026-12-09 that it does not share the key his other apps use. Every Sparkle
command below passes `--account seedbox`. Without it, the tools use the default
`ed25519` account, which holds that shared key.

#### Get Sparkle's tools

Sparkle's tools come with its Swift package. Do this at the start of every new
Terminal window that uses `$SPARKLE_BIN`, because a new window doesn't remember
it. Start in the top folder of a clean, up-to-date copy of `main`:

```sh
unset SPARKLE_BIN
git diff --quiet HEAD -- SeedBox.xcodeproj &&
  SPARKLE_DOWNLOAD="$(mktemp -d -t seedbox-sparkle)" &&
  xcodebuild -resolvePackageDependencies -project SeedBox.xcodeproj -scheme "Seed Box Direct" -derivedDataPath "$SPARKLE_DOWNLOAD" -onlyUsePackageVersionsFromResolvedFile &&
  test -x "$SPARKLE_DOWNLOAD/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys" &&
  test -x "$SPARKLE_DOWNLOAD/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" &&
  SPARKLE_BIN="$SPARKLE_DOWNLOAD/SourcePackages/artifacts/sparkle/Sparkle/bin" &&
  echo "Sparkle's tools are ready."
```

Each line runs only if the one before it worked. The new folder holds only the
Sparkle version that Seed Box pins, never one left by an older build or another
app. If the last line isn't `Sparkle's tools are ready.`, stop: `$SPARKLE_BIN`
stays empty, and the commands below refuse to run without it. On a shared Mac,
this download needs a booking, as a build does.

#### Create the key

This is done once, ever, on the release Mac. An agent may do it, but only as
`REPO_AGENTS.md` › Keys and signing says. Once Sparkle's tools are ready, run:

```sh
"${SPARKLE_BIN:?Get the tools first}/generate_keys" --account seedbox
```

`generate_keys` stores the private key in the login Keychain and prints the
public key. If the `seedbox` account already holds a key, it prints that key's
public key and makes no new one. Put the public key in the
`SEEDBOX_SPARKLE_PUBLIC_ED_KEY` build setting of both `Seed Box Direct`
configurations. The public key is safe to commit; the private key is not.

#### Back up the key

Only Ryan does this, as soon as the key exists. It needs nothing from whoever
created the key, and no command here can create or change one. If macOS asks to
let `generate_keys` use the key, enter your Mac password and click **Allow**.
Use one window for all the steps, and keep it open until step 6 is done.

1. Open a new Terminal window and go to your copy of Seed Box:

   ```sh
   cd ~/Developer/SeedBox
   ```

2. Run the commands under [Get Sparkle's tools](#get-sparkles-tools) in that
   window. If the last line isn't `Sparkle's tools are ready.`, stop and tell
   Claude.
3. Print the public key. It must match the one recorded on #113. If it doesn't,
   or no key is found, stop and tell Claude:

   ```sh
   "${SPARKLE_BIN:?Get the tools first}/generate_keys" --account seedbox -p
   ```

4. Export the private key into a new folder inside your own temporary folder.
   Only you can open that folder, and iCloud and Time Machine skip it. Each line
   runs only if the one before it worked, and `umask 077` makes the file readable
   by you alone:

   ```sh
   unset SEEDBOX_KEY_BACKUP
   SEEDBOX_KEY_BACKUP="$(mktemp -d -t seedbox-key)" &&
     (umask 077 && "${SPARKLE_BIN:?Get the tools first}/generate_keys" --account seedbox -x "$SEEDBOX_KEY_BACKUP/seedbox-sparkle-private-key") &&
     test -s "$SEEDBOX_KEY_BACKUP/seedbox-sparkle-private-key" &&
     test "$(stat -f '%Lp' "$SEEDBOX_KEY_BACKUP/seedbox-sparkle-private-key")" = 600 &&
     echo "The key is exported."
   ```

5. Do this step only if the last line was `The key is exported.` Show the key and
   save it in your password manager. Never send it to anyone, including Claude:

   ```sh
   cat "$SEEDBOX_KEY_BACKUP/seedbox-sparkle-private-key"
   ```

   If the last line was anything else, skip this step, do step 6, and tell
   Claude. Don't export the key again until the cause is found.
6. Always do this step. It deletes only the exported file and the folder that
   step 4 made:

   ```sh
   if [ -d "$SEEDBOX_KEY_BACKUP" ]; then
     rm -f -- "$SEEDBOX_KEY_BACKUP/seedbox-sparkle-private-key" &&
       rmdir -- "$SEEDBOX_KEY_BACKUP" &&
       echo "The exported copy is deleted."
   else
     echo "Step 4 made no folder, so there is nothing to delete."
   fi
   ```

   If you see either message, close the window. If you see neither, leave it open
   and tell Claude.
7. Tell Claude whether the backup is saved. That confirms only the backup.
   Signing an update still needs its own approval.

Without the private key, existing installs cannot accept new updates until the
key is rotated, which is a slower, multi-release process.

## Mac App Store Flow

Use this path for a sandboxed App Store submission candidate:

1. Open `SeedBox.xcodeproj`.
2. Choose the **Seed Box** scheme.
3. Confirm `MARKETING_VERSION` matches the App Store Connect version being
   uploaded.
4. Confirm `CURRENT_PROJECT_VERSION` is greater than every build number already
   uploaded for that App Store Connect version.
5. Choose **Product > Archive**.
6. In Organizer, choose **Distribute App**.
7. Choose **App Store Connect** distribution.
8. Upload the archive and finish release setup in App Store Connect.
9. Keep the archive's debug symbols, as [Debug Symbols](#debug-symbols) says.

The App Store handles public update delivery for this distribution path.

## Steam Flow

Use this path for the Steam-compatible macOS build:

1. Open `SeedBox.xcodeproj`.
2. Choose the **Seed Box Steam** scheme.
3. Confirm `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` match the App Store
   candidate for the same product release.
4. Choose **Product > Archive**.
5. In Organizer, choose **Distribute App**.
6. Choose **Developer ID** distribution.
7. Let Xcode sign and notarize the app.
8. Keep the archive's debug symbols, as [Debug Symbols](#debug-symbols) says.

The Steam scheme uses `Release Steam`, hardened runtime, and
`ENABLE_APP_SANDBOX = NO`. It does not weaken library validation or permit
dynamic-loader environment variables. Add a narrowly scoped entitlement only
if a future, tested Steamworks integration proves that it is required. The
normal **Seed Box** scheme continues to use `SeedBox/Sandbox.entitlements` for
the App Store candidate.

## Automated Developer ID ZIP

Use this path for repeatable GitHub direct-download and Steam packaging after
the Developer ID flow works.

Run the GitHub direct-download release flow:

```sh
SEEDBOX_NOTARY_PROFILE=seedbox-notary Scripts/release-zip.zsh --direct
```

Run the Steam-compatible release flow:

```sh
SEEDBOX_NOTARY_PROFILE=seedbox-notary Scripts/release-zip.zsh --steam
```

With no channel option, the script builds a Developer ID ZIP of the App Store
candidate. Use it only as a pre-submission check; it is not published.

The full flow uploads the zipped app bundle to Apple's notarization service.
That upload is required for Developer ID notarization before GitHub or Steam
distribution.

For a Developer ID export and packaging check without submitting to Apple:

```sh
Scripts/release-zip.zsh --direct --skip-notarization
Scripts/release-zip.zsh --steam --skip-notarization
Scripts/release-zip.zsh --skip-notarization
```

The script writes release artifacts to `dist/`, which is ignored by Git:

- `SeedBox-<version>.zip` and `SeedBox-<version>-manifest.json` (GitHub)
- `SeedBox-Steam-<version>.zip` and `SeedBox-Steam-<version>-manifest.json`
- `SeedBox-AppStoreCandidate-<version>.zip` and its manifest (check only)
- a `-symbols.zip` next to each of these, with that build's
  [debug symbols](#debug-symbols)

With `--skip-notarization`, each name also gets `-check`, as in
`SeedBox-check-<version>.zip`. Never publish those files.

The manifest records the release channel, version, build number, commit, bundle
identifier, team ID, ZIP file name, SHA-256 hash, and whether the ZIP was
notarized. It does not expose local archive, app, or output paths. After
`--archive-path` it has no commit, because an archive doesn't say which one it
was built from, so don't publish from such a run.

Each run uses a new owner-only directory in macOS's per-user temporary
directory. The script removes that workspace when it exits, including after a
failed release.

If Apple refuses the app, the script stops and removes the signed app. The
reasons are in Apple's log. `notarytool` prints the submission's ID, which this
needs:

```sh
xcrun notarytool log <submission ID> --keychain-profile seedbox-notary
```

## Debug Symbols

A crash report from a released version can be read only with the debug symbols of
that exact build. Building the same version again isn't sure to give matching
ones. When you publish a version, copy its symbols to the release's evidence
folder, and keep them as long as anyone may use that version. Don't publish them:
they name folders on the Mac that built the app.

- **From the release script:** copy the `-symbols.zip` next to the ZIP.
- **From Product > Archive:** copy the `dSYMs` folder inside the archive. In
  Organizer, Control-click the archive and choose **Show in Finder**. In Finder,
  Control-click it and choose **Show Package Contents**.

## Verification

The full release flow verifies:

- the project has no uncommitted changes, and Apple's notary service accepts the
  Keychain profile, before anything is built;
- the app has the `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` that
  `Version.xcconfig` sets;
- the app is signed by a Developer ID Application certificate for the expected
  team;
- the App Store-candidate build includes the sandbox, security-scoped bookmark,
  user-selected file access, and network client entitlements;
- the GitHub direct-download build has the same sandbox entitlements plus only
  Sparkle's two installer mach-lookup names, contains `Sparkle.framework`, and
  has the expected `SUFeedURL`, a non-empty `SUPublicEDKey`, and
  `SUEnableInstallerLauncherService = YES`;
- the App Store-candidate and Steam builds contain no `Sparkle.framework` and no
  mach-lookup exception;
- the Steam build omits the App Sandbox entitlement and unnecessary hardened
  runtime exception entitlements;
- no build has a Downloads folder entitlement, because imports use
  user-selected file access;
- debug signing entitlements are absent;
- the executable is universal (`arm64` and `x86_64`), and each architecture's
  own signature passes the entitlement checks above;
- notarization succeeds;
- the notarization ticket staples and validates;
- Gatekeeper accepts the stapled app;
- Gatekeeper accepts the final ZIP after local quarantine extraction.

After the first hosted release artifact exists, also download the ZIP from the
same place users will download it and open the app from `~/Downloads`. That is
the real end-to-end Gatekeeper check.

## Publishing a GitHub Release

The GitHub download checks
`https://github.com/fahlman/SeedBox/releases/latest/download/appcast.xml`.
GitHub serves that address from the newest published release that is not a
pre-release or draft, so **every GitHub release must attach an up-to-date
`appcast.xml`**, or existing installs stop finding updates.

1. Run the direct-download release flow above to produce the notarized
   `dist/SeedBox-<version>.zip`. Confirm that its manifest has
   `"notarized": true` and the commit you mean to release. Any trial of the app
   comes now, before the update is signed. If it finds a problem, start again
   from a fixed commit with a higher `CURRENT_PROJECT_VERSION`.
2. Make a new, empty folder outside the repository. Copy the new ZIP into it.
   For every release after the first, also download the previous release's
   `appcast.xml` into it. `generate_appcast` reuses an appcast it finds there
   and adds the new version, keeping the earlier entries and their download
   addresses.
3. Copy the version's release notes next to the ZIP. Their source is
   `Docs/ReleaseNotes/<version>.md` at the commit being released. In that file,
   each paragraph and list item is on one line, because the release page on
   GitHub shows every line end as a line break. The copy
   must be named `SeedBox-<version>.md`, because `generate_appcast` finds an
   archive's notes by the archive's file name. Step 4 copies them into the
   appcast, so the notes file itself is not uploaded. From the repository root:

   ```sh
   cp Docs/ReleaseNotes/<version>.md <folder>/SeedBox-<version>.md
   ```

4. Generate and sign the appcast with Seed Box's private key from the Keychain.
   In a new Terminal window, first [get Sparkle's tools](#get-sparkles-tools).
   If the output warns that `SUPublicEDKey` in the app does not match the key
   in the Keychain, stop: the update would be signed with a key the app
   rejects.

   ```sh
   "${SPARKLE_BIN:?Get the tools first}/generate_appcast" \
     --account seedbox \
     --embed-release-notes \
     --download-url-prefix "https://github.com/fahlman/SeedBox/releases/download/v<version>/" \
     --link "https://github.com/fahlman/SeedBox" \
     <folder>
   ```

   Without `--embed-release-notes`, Sparkle links to the Markdown file instead
   of copying it, and that link would point to a file the release never
   uploads. Before publishing, confirm that the new version's item in
   `appcast.xml` has a `<description sparkle:format="markdown">` holding the
   notes' text and no `sparkle:releaseNotesLink`. Its `<enclosure>` must have
   a `sparkle:edSignature`: when the keys don't match, `generate_appcast`
   still writes the item, without one.
5. Make a draft of the GitHub release from the commit in the manifest. Don't
   push the tag yourself: GitHub makes it when the draft is published, and a
   pushed tag can't be moved or deleted if a problem turns up before that.

   ```sh
   gh release create v<version> --draft \
     --target <full commit> \
     --title "Seed Box <version>" \
     --notes-file Docs/ReleaseNotes/<version>.md \
     dist/SeedBox-<version>.zip <folder>/appcast.xml
   ```

   Leave `old_updates/` and any delta files unattached unless they are
   deliberately published. Keep `dist/SeedBox-<version>-symbols.zip` as
   [Debug Symbols](#debug-symbols) says, and don't attach it.
6. Publish the draft only when Ryan has approved publishing this version:

   ```sh
   gh release edit v<version> --draft=false
   ```

7. Confirm that tag `v<version>` is on that commit. Confirm that the
   latest-download address serves the new appcast and that it lists the new
   version with a `sparkle:edSignature`.

The first release can only be checked for update **discovery**. The first real
end-to-end update test happens when the next version is published: install the
previous GitHub download, run **Check for Updates…**, and confirm it installs and
relaunches the new version.
