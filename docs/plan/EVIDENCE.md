# Evidence index

The plan/evidence notes live outside the code repo. Phase 2.1 is now **in** the repo and
tracked; Phase 2.2 is not built.

## Phase 0 — contract and spike

- `evidence/phase0-report.md`
- In repo at `07617cd`: `artifacts/phase0/report.md`,
  `artifacts/phase0/spike.json`, `artifacts/phase0/recovery.json`
- CLI 1.3.0; Editor 6000.6.12f1; auth fresh; license active; `DISPLAY=:0`;
  `StandaloneLinux64` listed; exit-6 reproduced as `COMMAND_FAILED` with an Editor
  open; Linux64 build 104 MB tree in Phase 0.5.

## Phase 1 — Pilot 0 baseline

- `evidence/pilot0-transcript.md`
- `evidence/pilot0-stalls.json` (13 stalls)
- `/tmp/opencode/pilot0/` (project, build, logs, screenshots)
- Result: 24m13s; playable 60 fps slice; 5 cells; hazard; 3 hearts;
  win/lose/restart; native 1920×1080 screenshots.
- Caveats: prompt-isolated, not `trial.sh`; no Unity Test Framework; FPS
  self-reported; 1600×900 win/lose/restart shots; XTEST host input; 101 MB build.

## Phase 1.1 — harness smoke

- `evidence/phase1.1-harness-transcript.jsonl`
- `evidence/phase1.1-leak-audit.json`
- `evidence/phase1.1-controlled-env.json`
- `/tmp/opencode/pilot0-harness2/` (full artifacts)
- Tarball `4a07f7...`; 9 docs-only entries; leak pass; auth fresh;
  model read `specs/pilot0.json`, printed `Signal Run` / `SMOKE`, `agent_end` 0
  in 7.2 s; no false stall.
- Commit `07617cd` (Phase 1.1 harness, provider seed, smoke agent).

## Phase 2 — scaffold

### 2.1 — done, fresh rebuild, 5/5 review

- Repo: `scaffold/` (70 source files, Unity 6000.6.12f1, URP 2D, Input System only,
  Pipeline, StandaloneLinux64); `Main.unity` has exactly 4 roots.
- Tracked evidence under `artifacts/phase2/`:
  - `phase2.1-report.md` — scope, fixes, limits, rollback
  - `review-ledger.md` — seven-round five-reviewer record; final **5/5 ACCEPT**
  - `MANIFEST.sha256` — hashes redacted logs, test XML/JSON, selfcheck, `make new`,
    watchdog snapshot, report and baseline; `make check-hashes` also checks tracked status
  - `restart-baseline.md` — pre-phase2 tag and restored-state record
  - `editmode.xml` / `playmode.xml` — 5/5 EditMode; PlayMode 1 pass, 6 expected fails
  - `selfcheck.json`, `console-status.json`, `makenew.txt`, `makenew-pilot0.txt`,
    `editmode-test.log`, `playmode-test.log`, `watchdog-2.1.log`
- Fix commits: `f76e250` (fresh 2.1), `ec671e5` (audit fixes + redaction), `02442e7`
  (docs), `3764ac1` (ledger close). Tag `pre-phase2` at `07617cd`.
- `make new SLUG=fixture` produces 71 files (70 tracked scaffold + spec), no
  Library/Builds, template 0444, game manifest verifies; `pilot0` is refused (AC mismatch).
- Watchdog: proof `aut_25c7498b0001vSbHz7x1Jz292U` fired once at 20:18:54Z; recurring
  `aut_25c7498b40018V2w2fvYtn1Hlk` active every 15 min.
- Security: test logs had `-accessToken`/`-hubSessionId`; values are `[REDACTED]` in the
  repo. Raw copies remain only in harness-local checkpoint refs/reflog and an ignored
  `artifacts/phase0.5/build.log` (also redacted). **Owner action: rotate the Unity Hub
  token; never push/mirror checkpoint refs or force-add that ignored log.**

### 2.2 — done, five-branch gate, 5/5 final ACCEPT

- Stage freeze: `956256b` (report/integration evidence/live manifest). Merge `b36cf49`;
  fault acceptance `f23d27c`.
- Final synchronized critic round: **5/5 ACCEPT**.
  - A core `894866a` — `be-superintelligent` — `2.2-BR-A-RF`
  - B play `4826b35` — `be-ambitious` — `2.2-BR-B-RF`
  - C smoke `de29dab` — `earn-your-tokens` — `2.2-BR-C-RF`
  - D data `3eeccf5` — `be-delusional` — `2.2-BR-D-RF`
  - E scope/faults `529b9a7` — `move-37` — `2.2-BR-E-RF`
- Actual canonical player: executable `acca1b85…`, tree `63f5f7ce…`, 183 files, source
  `ae87482` / code `38c585a`, boot GUID `f5ef2da0…`; preserved at
  `/tmp/opencode/phase2.2-core-player-38c585a-actual/fixture`. No normalization; retired
  `82a878ad…`, `924f4e50…`, `462213…` are stale/superseded only.
- Tracked evidence under `artifacts/phase2.2/`:
  - `REPORT.md` — scope, branch table, integrated gates, limits, rollback/security
  - `review-ledger.md` — every branch/fix/final-round verdict and the final 5/5
  - `MANIFEST.sha256` — 235 live entries; `make check-hashes` verifies tracked status
  - `core/`, `checkers/`, `play/`, `smoke/`, `faults/`, `integration/` — branch and
    integrated evidence/logs
  - `unity/faults.accepted.json` — committed 8/8 acceptance, hash `31e7566c…`
- Integrated gates: empty-scaffold `make verify` exits 2 at S1 test (EditMode 5/5,
  PlayMode 1/7 with AC2–AC7 red as required); `check_docs`, `check_toolchain`,
  `check_spec`, `check_quality` pass; `check_trace`/`check_evidence` fail as expected on
  the empty scaffold; `check_scope` passes on a clean trial checkout; `fault_accept`
  8/8; `make check-hashes` 0.
- Limits: six native state captures and real win/lose/restart require Phase 3 gameplay;
  the 30 fps 33.35 ms measurement-rounding exception is owner-signed; the
  development-repo `check_scope` ignored Phase 0 exception is owner-accepted, with the
  clean-trial-checkout proof. No push; token rotation remains an owner action.

### Rolled-back Phase 2 reference

- `/tmp/opencode/phase2-abandoned.bundle`
- `/tmp/opencode/phase2-main.patch`
- `/tmp/opencode/phase2-sibling.patch`
- Main commits (not in repo): `b02a1ee`, `3e98cf0`, `3756e19`
- Duplicate worktree `.worktrees/phase2` (`phase2-impl`, 1.7 GB) removed.
- Reason: reference only; duplicate implementer spawned; not trusted. The fresh 2.1
  rebuild did not use these; hashes are in `restart-baseline.md`.

## Reviews

- `reviews/phase1-review.md`
- `reviews/phase1.1-review.md`
- `reviews/phase2-review.md` (pre-rebuild)
- `reviews/phase2.1-review.md` (fresh rebuild, 5/5 ACCEPT)
- `reviews/phase2.2-review.md` (five-branch gate, final 5/5 ACCEPT)
- In repo: `artifacts/phase2/review-ledger.md` (Phase 2.1, seven rounds, 5/5 ACCEPT)
- In repo: `artifacts/phase2.2/review-ledger.md` (Phase 2.2, five branches, reused
  critics, final synchronized 5/5 ACCEPT)
- Review loop protocol: `HANDOFF.md`; implementers and critique agents are separate
  classes. Phase 2.2 used one distinct skill per reused branch critic and a final
  synchronized all-ACCEPT round before merge.

## Plan

- `PLAN.md` (final v9 plan; unchanged contract)
- `PHASES.md` (phase map/status)
- `REBUILD.md` (how to rebuild / current starting point)
- `HANDOFF.md` (next-session state, delegation and review protocol)
- `EVIDENCE.md` (this index)

## Repo state

- `testing-unity` at `956256b` Phase 2.2 stage freeze; docs sync commit follows on top;
  clean; `main...origin/main` was `[ahead 3]` at stage freeze (`[ahead 4]` after docs sync);
  no push.
- No `games/`, `scaffold/Library/`, `scaffold/Logs/`, `Builds/`, or Unity process in the
  stage tree. `make check-hashes` green; `scaffold/` is source-only (70 files).
