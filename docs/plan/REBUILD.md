# How to rebuild the Unity autonomy harness

This is the rebuild/handoff guide. Phase 2.1 and Phase 2.2 are in the repo; Phase 3 is next.
It assumes:

- Repo: `/home/sahil/Desktop/games/AI(games)/testing-unity`
- Plan: `../testing-unity-plan/PLAN.md`
- Repo state: `956256b` Phase 2.2 stage freeze; docs sync commit follows on top; clean;
  ahead 3 at stage freeze (`ahead 4` after docs sync); no push
- Actual canonical player: executable `acca1b85…`, tree `63f5f7ce…`, 183 files,
  source `ae87482` / code `38c585a`; preserved copy under
  `/tmp/opencode/phase2.2-core-player-38c585a-actual/fixture`
- Unity CLI 1.3.0 at `~/.local/bin/unity`; Editor 6000.6.12f1 at
  `/home/sahil/Unity/Hub/Editor/6000.6.12f1`
- License active; CLI auth session may be stale until re-authenticated
- Display `:0`; ≥80 GiB free; one Unity Editor at a time

**Delegation rule for the next session:** the orchestrator must create **visible T3
implementer thread(s)**; it does not implement itself. For a large stage the owner may
approve a branch split: one implementer per disjoint path set, one reused critic per branch
with one distinct skill, a final synchronized 5/5 ACCEPT round, then merge. Phase 2.2 used
five implementers and five reused critics. Invisible native subagents require explicit owner
approval. Do not reuse an implementer as a critic or a critic as an implementer.

## Phase 0 — contract and spike

Already in the repo at `07617cd`:

```bash
make check-hashes
make doctor PHASE=1
scripts/probe_recovery.sh --phase 0
scripts/trial.sh --dry-run
```

Expected: hashes verify; doctor exits 0 with only non-Pipeline loopback warnings;
phase-0 probes are `informational`; trial dry-run writes a docs-only tarball,
prompt, transcript, stalls, leak audit, manifest.

Phase 0 evidence: `artifacts/phase0/report.md`, `artifacts/phase0/spike.json`,
`artifacts/phase0/recovery.json`.

## Phase 1 — Pilot 0 (docs-only baseline)

The baseline tarball contains only:

- `UNITY.md`
- `unity/*.md`
- `specs/pilot0.json`

No `Makefile`, `scripts/`, `docs/BUDGET`, `artifacts`, `trials`, `refs`, or `.git`.
The task is an **attempt**, not acceptance: watch the agent, record every missing
gate/stall; `done_when` is not `make verify` yet.

Harness smoke (short, reproducible):

```bash
scripts/trial.sh --rev <pin> --out-dir /tmp/opencode/pilot0-harness \
  --network model --stall-gap 30 --agent scripts/agent_smoke.sh
```

The smoke should show the model reading `specs/pilot0.json` and printing a marker;
the full 30–45 minute game attempt uses the same harness with a longer agent command.

Pilot 0 result to preserve: 24m13s, playable 60 fps Linux build, 5 cells, hazard,
3 hearts, win/lose/restart; 13 stalls. It was prompt-isolated, not `trial.sh`-isolated;
treat it as discovery evidence, not the A/C ablation arm.

## Phase 2 — zero-gameplay verification scaffold

Phase 2 was rolled back once, then **2.1 was rebuilt fresh** and closed by a seven-round
five-reviewer loop (5/5 ACCEPT). Phase **2.2 was built on five disjoint branches** with five
implementers and five reused critics, and closed by a final synchronized **5/5 ACCEPT** at
stage freeze `956256b` (merge `b36cf49`, fault acceptance `f23d27c`). Phase 3 is next.

### 2.1 Scaffold (done at `3764ac1`)

Create `scaffold/` with Unity 6000.6.12f1, 2D URP, `com.unity.pipeline`, new Input
System only, and StandaloneLinux64:

- Empty `Assets/Scenes/Main.unity`: camera, 2D light, `GameRoot`, `RunProbe`. No
  player, cells, hazard, UI, win/lose, or gameplay.
- `GameRoot` observable state seam: state, cells, hearts, player/cell/hazard
  positions, start/restart, test hooks; hooks must be batch/test-only.
- `RunProbe` writes frames, play frames/seconds, p95, state transitions, Play-entry
  count, resolution/window mode, nonce, run id to JSON.
- `AgentCommands.cs` `[CliCommand] agent selfcheck` returns project/scene/input/build
  JSON.
- `AcceptanceTests` AC1–AC7 with `InputTestFixture`; `ConfigTests` for settings.
- `make new SLUG` copies scaffold + `specs/<slug>.json`; no Library/Builds.

Post-audit 2.1 decisions now fixed in the repo:

- AC2–AC7 are **input-driven**: Space/Enter start, R restarts, arrows **and** WASD move;
  AC7 asserts `PlayerPosition` resets to a non-zero configured start.
- `AC-MANIFEST.json` binds AC IDs → test methods → meanings. It and
  `AcceptanceTests.cs` are hashed in `scaffold/MANIFEST.sha256`; 2.2 `check_trace` must
  compare game files to the scaffold manifest, never a game-writable manifest.
- `AcceptanceTests.cs.sha256` is the copy-time sidecar; `make new` verifies source +
  scaffold manifest + copied hash, then `chmod 0444`.
- `specs/fixture.json` matches AC-MANIFEST exactly; `make new` refuses divergent specs
  (pilot0 is historical and is refused).
- `make new` copies **tracked** scaffold files only and asserts count = source + 1 (spec).
- `scaffold/MANIFEST.sha256` + `artifacts/phase2/MANIFEST.sha256` are live-verified by
  `make check-hashes`; `PACKAGES_LOCK` is compared to the scaffold lock; preflight excludes
  generated `games/` by pathspec while keeping it visible to `check_scope`.
- Hooks are editor-compiled and throw unless `Application.isBatchMode`; `unity test` is batch.
- Empty-scaffold PlayMode state is AC1 green, AC2–AC7 red with `Space must start the run`.

### 2.2 Gates (built and accepted)

- `make verify` = test (Editor closed) → build (batch; wait for
  `Build Finished, Result: Success` + provenance) → play (live Editor) →
  `smoke_player` → every checker.
- `play_verify`: six **native** 1920×1080 state captures (title, play, win, lose,
  restart) + 20 s clip; never Editor Game-view upscale.
- `smoke_player`: 60 s / ≥3600 frames at 60 fps (≥1800 at 30), p95 median-of-3
  ≤16.7 ms (≤33.3 at 30), exactly one `state=Play`, pointer parked.
- Checkers: `check_trace`, `check_scope`, `check_docs`, `check_spec`,
  `check_quality`, `check_toolchain`, `check_evidence`; zero tests = fail.
- `check_trace` must hash `AC-MANIFEST.json` + `AcceptanceTests.cs` against
  `scaffold/MANIFEST.sha256` and resolve the named test methods.
- `check_scope` must scan the whole tree union tracked + untracked + ignored and allowlist
  `games/<slug>/**`; `check_spec` recomputes root↔game spec hashes, no game-side pass input.
- `fault_accept`: 8/8 faults map to S1/S3/S4/S6/S8/S11/S13; hash-bound.
- `check_evidence` must reject zero samples, short play, empty nonce, and Editor-resolution
  captures; only a player run can satisfy native 1920×1080.
- Spec schema: `target_platform`, `artifact`, `capture_resolution`, `target_fps`,
  `input_mode`, `acceptance_environment`, `additionalProperties: false`.

An empty scaffold must fail `make verify` at named gates, never pass. Full green
requires Phase 3 gameplay.

**2.2 status (done at `956256b`):** five branches merged (`b36cf49`); final synchronized
5/5 ACCEPT; `fault_accept` 8/8 (`f23d27c`); `make check-hashes` live-verifies the 235-entry
2.2 manifest; the empty scaffold `make verify` exits 2 at the AC/test gate (EditMode 5/5,
PlayMode 1/7 with AC2–AC7 red as required). `check_docs`, `check_toolchain`, `check_spec`,
`check_quality` pass; `check_scope` passes on a clean trial checkout and is documented with
the development-repo ignored Phase 0 exception. The actual canonical player is executable
`acca1b85…`, tree `63f5f7ce…`, 183 files (source `ae87482` / code `38c585a`, no
normalization). The 30 fps 33.35 ms measurement-rounding exception is owner-signed; 60 fps
stays exact 16.7.

### 2.3 Do not repeat the failure

- Default: one implementer per phase, as a visible T3 subagent thread. The orchestrator
  must not implement the stage itself; it reviews, integrates and gates.
- For a large stage the owner may approve a branch split: one visible implementer per
  disjoint path set, each in its own worktree/branch. Never two implementers on the same
  files; merge only after all report.
- Critics are separate, read-only, reused sessions: one distinct skill per critic, one
  critic per branch. The owner approved reuse across rounds for Phase 2.2; the final gate is
  a synchronized all-ACCEPT round before merge. Implementers never serve on the panel.
- Do not spawn a replacement implementer if a tool call is interrupted; do not use invisible
  native subagents without explicit owner approval.
- Check `git worktree list` before and after spawning; keep the visible 15-minute watchdog
  (`aut_25c7498b40018V2w2fvYtn1Hlk`), stop on duplicate.
- Commit the report/evidence, generate the top-level manifest, run `fault_accept --reaccept`
  and the integrated gates, then update the plan folder only with owner approval. No push.
  `check_scope` must be proven on a clean trial checkout; historical ignored development
  artifacts are not part of the stage harness.

## Phase 3–7

- **3 Pilot 1:** docs + scaffold; run phase-1 probes only after preflight green +
  scaffold; if a probe fails, author `unity/cli-contract.md` immediately and run
  Pilot 2 before release.
- **4 Author/prune:** `AGENTS.md` ≤450 B if used; spec/quality JSON; H123, every
  line cites a stall/gate; default delete.
- **5 Release acceptance:** 3/3 primary + 1/1 second model; six native shots +
  20 s; blind critic; 60 s human veto; p95.
- **6 F1Z-D:** A/A′/B/C/D, `contested.flag`, 15/18/21 runs; D may delete AGENTS
  only after safety relocation and negative-control.
- **7 Steady state:** no growth above active ceiling without equal deletion; CI
  after green; optional second spec.

## Archived Phase 2 reference

- `/tmp/opencode/phase2-abandoned.bundle`
- `/tmp/opencode/phase2-main.patch`
- `/tmp/opencode/phase2-sibling.patch`

These are reference only. The fresh Phase 2.1 rebuild did **not** use them; their hashes
are recorded in `artifacts/phase2/restart-baseline.md`. Do not merge or resurrect them.

## Current starting point (next session)

```bash
cd /home/sahil/Desktop/games/AI(games)/testing-unity
git status -sb                    # stage freeze 956256b + docs sync commit; clean; no push
git worktree list
make check-hashes                 # scaffold + Phase 2.1/2.2 evidence + lock + logs
bash scripts/fault_accept.sh --verify-only   # committed 8/8 acceptance
scripts/preflight.sh --phase 0    # expect stale-auth warning; no Unity editor open
```

Read `artifacts/phase2.2/REPORT.md`, `artifacts/phase2.2/review-ledger.md`,
`artifacts/phase2/phase2.1-report.md`, and `artifacts/phase2/review-ledger.md` before
touching Phase 3. Phase 3 needs an explicit owner GO; do not implement it in the
orchestrator session. Use a visible implementer thread (or owner-approved disjoint split)
and the reused-critic gate model.
