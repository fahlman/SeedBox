# Seed Box Roadmap

This file tracks planned work that should not live only in chat history. It is
not a release promise; it is a shared checklist for choosing the next focused
task.

## Current Priority

### Release trust and updates

- Build the full product first; do not remove features from the App Store
  candidate based only on guessed review outcomes.
- Release the GitHub download first (#113). It is sandboxed and updates itself.
- Keep one codebase for the GitHub download, the sandboxed App Store candidate,
  and the non-sandboxed Steam build.
- Prepare the App Store and Steam release paths in parallel so either channel can
  ship the same product promise.
- Use the Developer ID ZIP release script for the GitHub download, Steam
  packaging, and notarization checks.
- Confirm Gatekeeper behavior for the GitHub download and Steam.
- Use GitHub issues labeled `store-readiness` for store validation and
  storefront-specific decisions; keep feature implementation work in the
  feature issues.

## Next Product Features

### Update management

The current update check is informational. A complete update workflow must
safely help users acquire and install newer mod versions without silently
downloading or replacing anything.

- Design safe mod update downloading before implementation.
- Download and install available mod updates only after clear user approval.
- Add a SMAPI install/update assistant.
- Keep automatic SMAPI install/update separate from the guided assistant because
  it has different store-review and trust implications.

### Saved Searches

Saved Searches are reusable Library filters. They are not manually edited by
adding or removing mods, and they are not applied to the Mods folder like Mod
Sets. Users edit the search/rule that defines the results.

- Let users save the current search as a Saved Search.
- Let users rename, edit, duplicate, and delete user-created Saved Searches.
- Reuse the existing search parser first.
- Consider a native AppKit `NSPredicateEditor` rule builder later if plain
  search text becomes too limiting.

### Dependent mod sets

A regular Mod Set can inherit from another regular Mod Set, so a player can
start with a baseline set and layer optional collections on top. Seed Box
already stores and resolves these chains, and shows what is inherited.

- Let users change the base of a Mod Set they already have (#37). New and
  duplicated sets already offer the choice.
- When a base is deleted, keep each dependent set's mods on or off as they were,
  and let Undo restore the base and the links (#36).
- Keep Saved Searches separate from inheritance because they are filters, not
  enable/disable configurations.

### Mod Set portability and sync

Seed Box exports, shares, and imports Mod Sets as `.seedboxset` files.

- Try sharing one with a real macOS destination (#45).
- Add iCloud sync for Mod Set definitions after local persistence and
  export/import semantics are stable.

## Product Polish

- Create a real app icon.
- Keep improving Help content as workflows settle.
- Do a hands-on accessibility pass with VoiceOver and keyboard navigation.

## Release Discipline

- Discuss continuous integration after the release path is clearer.
- Keep full test-suite verification as the default checkpoint before pushing
  behavior changes.
- Complete Steam/App Store release readiness: App Store Connect, Steamworks,
  metadata, App Privacy labels, screenshots, Gatekeeper validation, and the
  dual-channel verification checklist.
- Publish a public privacy/support site before App Store submission.
