# Phase 2.1 report — zero-gameplay scaffold (fresh rebuild, post-audit)

Date: 2026-12-09 UTC (local 2026-12-10 +0530).
Starting point: `f76e250`; this report is on the fix commit that applies the five-reviewer
resolution plan. Five reviewers independently returned `PLAN: ACCEPT` (round 4).

## What changed after the review

The scaffold was rebuilt fresh, then audited by five independent reviewers through four
rounds. The accepted fixes applied here:

- **Evidence is tracked.** `artifacts/phase2/MANIFEST.sha256` covers the XML/JSON/log/txt
  evidence; `make check-hashes` runs `sha256sum -c` and `git ls-files --error-unmatch`.
- **Selfcheck gates packages.** `AgentCommands.ok` requires the pinned Input System 1.20.1,
  URP 17.6.0, test-framework 1.8.0 and Pipeline 1.0.1; failures name `packages`.
- **Probe replace is atomic.** `RunProbe` uses `File.Replace` when a destination exists,
  otherwise `File.Move`; no delete-first window.
- **AC semantics are bound.** `AC-MANIFEST.json` maps AC1–AC7 to test methods and meanings;
  both it and `AcceptanceTests.cs` are in `scaffold/MANIFEST.sha256`. 2.2 `check_trace` must
  compare game files to the scaffold manifest and never trust a game copy.
- **Control contract is input-tested.** AC2 presses Space, resets via the editor-only hook,
  presses Enter; AC3 runs arrows and WASD as separate Space-started runs; AC7 presses R and
  asserts hearts, cells, serials and player-position reset. Empty scaffold now fails AC2–AC7.
- **Hooks are batch/test-only in practice.** `UNITY_EDITOR` compile plus a guard that throws
  `InvalidOperationException` unless `Application.isBatchMode`; `unity test` is batch.
- **Template is hash-bound at copy time.** `AcceptanceTests.cs.sha256` is in the scaffold
  manifest; `make new` verifies source + scaffold manifest + copied hash, then `chmod 0444`.
- **Copy is tracked-only.** `make new` copies `git ls-files` entries (no Library/Temp/residue),
  asserts destination count = source + 1 (the spec), and updates the productName manifest entry.
- **`make new` refuses divergent specs.** `specs/fixture.json` matches AC-MANIFEST exactly;
  `pilot0` is refused because its AC7 means 60 fps, not restart.
- **Lock and hash gates are live.** `preflight.sh` compares `PACKAGES_LOCK` to the scaffold
  lock; `make check-hashes` verifies scaffold + evidence + test logs.
- **Preflight excludes generated `games/` by pathspec**, not `.gitignore`, so 2.2 `check_scope`
  can still see game files.
- **Config C2** checks the resolved active URP asset actually references `Renderer2D`.
- **Watchdog.** Visible recurring task `aut_25c7498b40018V2w2fvYtn1Hlk` runs `scripts/watchdog.sh`
  every 15 minutes, read-only, logging worktree/process deviations. A one-shot proof task
  `aut_25c7498b0001vSbHz7x1Jz292U` fired once at 20:18:54Z to confirm the scheduler executes the
  quoted path; the recurring task is active and due 20:32:54Z. The 19:51Z/20:00Z lines are manual
  post-audit snapshots; the 2.1 build period had no scheduled 15-minute watchdog. That gap is
  disclosed, not backdated.
- **Logs are redacted.** The committed test logs contain `-accessToken`/`-hubSessionId` flags
  with their values replaced by `[REDACTED]`; evidence hashes were regenerated before commit.

## Scaffold

- 70 source files, no `Library/`, `Builds/`, `Logs/`, `UserSettings/`.
- `Assets/Scenes/Main.unity`: exactly 4 roots — Main Camera, Global Light 2D, GameRoot,
  RunProbe; no player, cells, hazards, UI, win/lose, or gameplay.
- `GameRoot`: Title/Playing/Won/Lost; hearts, cells, hazards, positions, `StartRun`,
  `RestartRun`, `StateChanged`, `PlayEntryCount`, `RunSerial`; editor-only hooks with the
  batch guard.
- `RunProbe`: run_id, nonce, frames, play_frames/seconds, p50/p95/p99/mean/max, state
  transitions, play_entries, resolution/modal, editor/batch flags, atomic final write.
- Packages: URP 17.6.0, Input System 1.20.1, test-framework 1.8.0, Pipeline 1.0.1,
  2D common 15.0.0, uGUI 2.6.0, built-in modules.
- Settings: Input System only (`activeInputHandler: 1`), 1920×1080, Windowed,
  StandaloneLinux64, Main enabled in build list.

## Verification

| Check | Command | Result | Evidence |
|---|---|---|---|
| Compile | Editor import + `unity recompile scaffold` | 0 errors, 0 warnings | console below |
| Selfcheck | `unity command agent selfcheck` | exit 0, `ok true`; scene, input, build, packages green | `artifacts/phase2/selfcheck.json` |
| EditMode | `unity test scaffold --mode EditMode -o artifacts/phase2/editmode.xml` | 5/5 passed | `artifacts/phase2/editmode.xml` |
| PlayMode | `unity test scaffold --mode PlayMode -o artifacts/phase2/playmode.xml` | 7 tests, 1 pass, 6 fail (AC2–AC7) — expected | `artifacts/phase2/playmode.xml` |
| Post-test console | `unity command console status` (after both test runs) | 0 errors, 0 warnings, `compilationFailed false` | `artifacts/phase2/console-status.json` |
| `make new` | `make new SLUG=fixture` | 71 files, source 70 + spec, hash match, mode 444, no Library/Builds, game manifest verifies | `artifacts/phase2/makenew.txt` |
| `make new` refusal | `make new SLUG=pilot0` | exit 2: AC1 divergence, no destination | `artifacts/phase2/makenew-pilot0.txt` |
| Hashes | `make check-hashes` | docs + scaffold + evidence + lock + logs pass | `artifacts/phase2/MANIFEST.sha256` |
| Watchdog | scheduled shell | one-shot fired 20:18:54Z; recurring active; manual snapshots 19:51/20:00Z | `artifacts/phase2/watchdog-2.1.log` |

PlayMode per-test: AC1 Passed; AC2–AC7 Failed with `Space must start the run`, because the
scaffold's `Update` is deliberately empty. This is the intended empty-scaffold state; `make
verify` must fail at these named ACs until Phase 3 gameplay exists.

Hashes:
```
AcceptanceTests.cs          bea758eb720b6af7a94c84bb878ae1c7db19432dfb51fc78cebee06560e3e2c0
Assets/Scenes/Main.unity    897e1a41993507891eae34c9af3a3c9cbb82ed31a6d1bce148f32e7980216c33
Packages/manifest.json      237e929380aa5922bc9554c354f8d7b65671408539b9e05e4a0deec1ebeb657b
Packages/packages-lock.json 31f4cd398a947e7d7045f98b5e30a1183beabe99826e8458372aebc6393603b3
scaffold/MANIFEST.sha256    4f8e3e780c7066ec6f2c94abe752d1a59b0231874274b261b33e91312aeba768
specs/fixture.json          6f1de3b6e994e45e794fd0f22eff70172890ac1a2ff8f0cd61805d40e12694dc
```

## Deferred to Phase 2.2 (named checks)

- `check_spec.py` recomputes root↔game spec hashes (C04/F15).
- `check_scope` scans tracked + untracked + ignored whole tree, allowlist `games/<slug>/**`.
- `check_trace` hashes AC-MANIFEST + AcceptanceTests against the scaffold manifest, resolves
  method names, and rejects edited game copies.
- Trigger-enter fixture (N-R2-1); motion-hazard test (N-static-hazard).
- Backlog: hook authority/transform sync, test-config precedence, time budget, extra
  cameras/lights, probe bind ordering, default probe path, zero-sample/short-play rejection,
  nonce freshness, domain-reload statics, watchdog continuity, native player shots, committed
  build target, copy residue.
- `PHASES.md`/`EVIDENCE.md` status text is stale and needs owner-approved plan-folder edit.

## Limits and rollback

- No build, player smoke, p95 threshold, six native captures, or fault 8/8: those are 2.2.
- Template integrity is copy-time-only until 2.2 `check_trace` re-hashes.
- CLI auth session is stale; license is active; Phase 1 strict preflight still needs re-auth.
- 2.1 ran without a scheduled 15-minute watchdog record: only manual post-audit snapshots exist
  (19:51/20:00Z); the first scheduled proof fired 20:18:54Z. The historical gap is disclosed.
- Rollback: stop agents/Unity, `git reset --hard pre-phase2`, then
  `rm -rf scaffold/ games/ Library/ Builds/ artifacts/phase2/`; reset also deletes the tracked
  report/baseline. `git tag -d pre-phase2` removes the tag.
- No remote push.

The gate fix commit is `ec671e5`; the five reviewers' post-fix and re-check rounds are recorded
in `artifacts/phase2/review-ledger.md`. A local-only token copy remains in harness checkpoint
refs and reflog; rotate the Unity Hub token before any mirror/bundle, or never push those refs.
