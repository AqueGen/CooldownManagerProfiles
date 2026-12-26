# CooldownManagerProfiles

WoW addon: save, switch, and share Cooldown Manager layout profiles.

## Reference Sources
- Blizzard UI source: `G:\Games\wow-ui-source-live`
- C_CooldownViewer API: `Blizzard_APIDocumentationGenerated/CooldownViewerDocumentation.lua`

## WoW Addon Rules

### Taint Prevention
- **NEVER** call `EventRegistry:TriggerEvent()` or fire Blizzard internal events from addon code. Any Lua-level call into Blizzard's event/method system from addon context taints the execution, causing "secret value" errors in combat.
- **NEVER** call methods directly on Blizzard UI frames (e.g. `viewer:RefreshData()`, `viewer:CacheLayoutSettings()`). This taints the frame's cached data.
- **USE** Blizzard's C API functions (e.g. `C_CooldownViewer.SetLayoutData()`) — these are C-level and handle internal notifications without taint.
- **Loading a layout** goes only through `ns.Apply` in `Apply.lua`. From 12.2 it calls `C_CooldownViewer.SetLayoutData(data, true)`: the game reloads its own layouts at once, and a scan on the 12.2 PTR (out of combat) found no new tainted key. Before 12.2 the call has no reload argument, so `ReloadUI()` must follow it.
- Allowed reads on Blizzard's layout manager: the field `layouts`, `EnumerateLayouts`, `GetActiveLayoutID`, `HasPendingChanges`. Never `IsLoaded` or `GetCurrentSpecTag` (both store a field, so the value is tainted) and never a method that changes layouts (`RemoveLayout`, `CreateLayoutsFromSerializedData`, `SaveLayouts`).
- Tainted values on Blizzard frame fields persist until overwritten by secure (C-level) code or `/reload`.

### Lua Compatibility
- WoW's Lua supports `goto`/`::label::` syntax, but `goto` **cannot jump over local variable declarations** into their scope. Use `if/else` blocks instead.

### Tests
- `busted` from the addon folder (Lua 5.1). `tests/game.lua` is a fake Cooldown Manager, `tests/encoding.lua` holds real base64, deflate and CBOR.

### Look
- Read `DESIGN.md` before a change in the window.

## Release Process

Releases are driven by [release-please](https://github.com/googleapis/release-please) from **Conventional Commits**. Nothing is versioned by hand.

- Write commits as `feat: ...` (minor), `fix: ...` (patch), `feat!: ...` or a `BREAKING CHANGE:` footer (major). Anything else (`chore:`, `docs:`, `ci:`, `refactor:`) does not trigger a release on its own.
- On every push to `main`, `release-please.yml` opens or updates a **release PR** that bumps `## Version:` in `CooldownManagerProfiles.toc`, updates `CHANGELOG.md`, and updates `.release-please-manifest.json`.
- **Merging that PR** publishes everything: the `v<semver>` tag, the GitHub release, and the CurseForge/Wago upload.
- Packaging does not run inside the release-please job. A tag pushed with the default `GITHUB_TOKEN` does **not** start a tag workflow, and packaging on the branch push fails too: the packager reads the real `GITHUB_REF` (`refs/heads/main`) and skips with `Found future tag` (a step-level `env:` cannot override a reserved `GITHUB_*` variable). Instead the `package` job dispatches `release.yml` on the new tag - `workflow_dispatch` is the one event `GITHUB_TOKEN` may still start - so the packager runs with a real tag ref. `release.yml` stays `workflow_dispatch` only and doubles as the entry point for manual builds.
- `CHANGELOG.md` is **generated and accumulating** — release-please owns it. Do NOT hand-edit it and do NOT overwrite it with a single release's notes. The packager gets only the newest section, via `RELEASE_NOTES.md`, which CI extracts from `CHANGELOG.md` before packaging (it is gitignored and excluded from the zip).
- Never edit the `## Version:` line in `CooldownManagerProfiles.toc` by hand — it sits inside `# x-release-please-start-version` / `# x-release-please-end` markers. The TOC holds bare semver (`2.1.8`); tags keep the `v` prefix (`v2.1.8`).
- **NEVER** delete, force-push, or recreate tags/releases. CurseForge picks up every tag push and creates duplicate entries that cannot be removed. Always let a new release PR produce the next version instead.
- `version-check.yml` is now only a safety net (it tolerates a leading `v` on either side); release-please keeps the TOC and the tag in sync by construction.
