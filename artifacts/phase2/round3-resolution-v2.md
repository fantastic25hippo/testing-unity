# Round 3 resolution plan v2 — frozen `f76e250`

Supersedes `round2-resolution.md`. Five reviewers voted `PLAN: CHANGES` in round 3; this folds
their corrections. No code has been changed. Round 4 asks for a final ACCEPT/CHANGES vote.

## Fix list (2.1)

- **F01 evidence is live-verified.** Force-add `editmode.xml`, `playmode.xml`, `selfcheck.json`,
  `console-status.json`, `makenew.txt`, `editmode-test.log`, `playmode-test.log`.
  Add `artifacts/phase2/MANIFEST.sha256`; `scripts/check_manifests.sh` runs
  `sha256sum -c artifacts/phase2/MANIFEST.sha256` and `git ls-files --error-unmatch` on every entry.
  `make check-hashes` calls it. Report cites tracked blob IDs.
- **F02 selfcheck gates packages.** `AgentCommands.ok` requires exact pinned input/URP/test/pipeline
  versions; failures add a `packages` token; each missing/mismatched package names itself.
- **F03 atomic probe write.** `RunProbe.Write` uses `File.Replace(tmp,out,null)` when the destination
  exists, else `File.Move`; no `File.Delete` first. Report says “atomic replace where supported”.
- **F04 semantic AC manifest.** Add `Assets/Tests/PlayMode/AC-MANIFEST.json` mapping AC1–AC7 to
  test method + semantic. It and `AcceptanceTests.cs` are both hashed into
  `scaffold/MANIFEST.sha256`; 2.2 `check_trace` compares game files to the scaffold manifest,
  resolves method names, and never trusts a game-writable manifest. `specs/pilot0.json` stays
  historical; its AC7 is not template AC7.
- **F05 fixture spec, not pilot0.** Commit `specs/fixture.json` with `acceptance` checks exactly
  matching `AC-MANIFEST.json`. `new_game.sh` refuses a spec whose acceptance IDs/checks diverge.
  `make new SLUG=fixture` is the rerun; output records `spec_sha256`, `product`, AC hash, file
  count, no Library/Builds. No `spec.sha256` pass-input.
- **F06 input-only ACs.** AC2 presses Space; resets to Title with `TestConfigureRun`; presses
  Enter; both must reach Playing. AC3 runs arrows and WASD as separate runs, each started via
  Space. AC4/5/6 start via Space. AC7 starts via Space, then presses R and asserts Playing,
  Hearts, CellsRemaining, RunSerial, PlayEntryCount and `PlayerPosition == configured start`.
  No direct `StartRun`/`RestartRun` in the goal tests. AC7 uses a non-zero configured start.
- **F07 lock pin compared.** `scripts/preflight.sh` sha256s `scaffold/Packages/packages-lock.json`
  and includes `packages_lock_match` in `versions.match`; strict phase fails on mismatch when
  the scaffold exists. Game lock check moves to 2.2.
- **F08 scaffold manifest.** `scaffold/MANIFEST.sha256` lists all tracked scaffold files (same
  excludes as the tracked-file copy; no Library/Temp). `make check-hashes` runs
  `cd scaffold && sha256sum -c MANIFEST.sha256`. `AcceptanceTests.cs.sha256` is in the manifest.
- **F09 date.** Report line 3 becomes 2026-12-09 UTC (local 2026-12-10 +0530).
- **F10 rollback wording.** Baseline: reset deletes tracked report/baseline; ignored evidence
  survives until the explicit `rm -rf`; both stated.
- **F11 hook guard.** Hooks remain `#if UNITY_EDITOR`, call
  `RequireBatchTestContext()` which throws `InvalidOperationException` naming batch-mode
  (`-batchmode -runTests`). Comment: “editor-compiled, batch/test-only”. Verification runs
  `unity test` (batch); report records the mode.
- **F12 copy hash + mode, checked.** `new_game.sh` verifies the source `AcceptanceTests.cs` hash
  equals both the scaffold-manifest entry and the sidecar, copies tracked files, then asserts
  the copied hash equals the same value and `chmod 0444` succeeds. “Read-only” is narrowed to
  “hash-bound at copy; 2.2 check_trace re-verifies”.
- **F13 post-test logs are checked.** Save test logs; `scripts/check_manifests.sh` fails on
  `error CS`, `Compilation failed` or `Exception` in the logs, and hashes them in the evidence
  manifest. Report row is explicitly post-test, not pre-test.
- **F14 preflight pathspec, not ignore.** Do not add `games/` to `.gitignore`. `preflight.sh`
  status excludes `:(exclude)games/**` so `make new` does not false-red strict mode; games remain
  visible to `git ls-files --others`. 2.2 `check_scope` must scan tracked + untracked + ignored.
- **F15 root↔game spec.** `check_spec.py` recomputes `sha256(specs/<slug>.json)` and compares to
  `sha256(games/<slug>/spec.json)`; a game-side digest is provenance only, never a pass input.
- **F16 AC7 non-zero start** (covered in F06).
- **F17 resolved pipeline wiring.** `ConfigTests.C2` gets the active pipeline
  (`QualitySettings.renderPipeline` or `GraphicsSettings.currentRenderPipeline`), reads its asset
  path, and asserts that asset’s `m_RendererDataList` GUID equals `Renderer2D.asset.meta` GUID.
- **F18 tracked-file copy.** `new_game.sh` copies exactly `git -C scaffold ls-files -z` via tar;
  asserts destination count = source count + 1 (spec); no filesystem residue copying.

## Deferred to 2.2 with named checks

- C04 root↔game spec hash (F15 rule), no sidecar pass-input.
- C06 `check_scope` whole-tree union: tracked + untracked + ignored, allowlist `games/<slug>/**`.
- B01/B02/B03/B04/B05/B06/B07/B08/B09/B11/B12/B13/B15 backlog checks; B08 is closed by F17 and
  removed from the backlog.
- N-R2-1 trigger-enter fixture; N-static-hazard motion test.
- B14 plan-folder status update requires separate owner approval; no plan-folder edits now.
- B10: **DISCLOSED, owner decision.** 2.1 ran without the PHASES:33 15-minute watchdog. No
  retroactive record will be fabricated. Options: (a) start a visible 15-minute watchdog now
  for the remaining work and disclose the 2.1 gap, or (b) owner waiver. This is not silently
  marked fixed.

## Round 4 vote

For F01–F18 and deferred items: `ACCEPT` or `CHANGES: <ID> <smallest correction>`.
End `PLAN: ACCEPT | CHANGES | BLOCK`. For B10, vote `WATCHDOG-NOW` or `WAIVER`.
No new audit, no code edits, under 300 words.
