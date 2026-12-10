# Unity autonomy plan — phase map

This folder preserves the plan and rebuild notes **outside** the code repo. The repo
`/home/sahil/Desktop/games/AI(games)/testing-unity` is currently at:

- **HEAD:** `956256b` — Phase 2.2 stage freeze (report, integration evidence, live manifest); docs sync commit follows on top; tree clean; `main...origin/main` was `[ahead 3]` at stage freeze (`[ahead 4]` after docs sync); no project push
- **Present:** Phase 2.1 scaffold, Phase 2.2 verification layer, and tracked evidence under `artifacts/phase2/` and `artifacts/phase2.2/`; actual canonical player tree `63f5f7ce…`
- **Absent:** `games/`, `scaffold/Library/`, `scaffold/Logs/`, `Builds/`, Unity processes

Phase 2 was rolled back once (duplicate implementer). Phase **2.1** was rebuilt fresh and
closed by a seven-round five-reviewer loop (5/5 ACCEPT). Phase **2.2** was built on five
disjoint branches with five implementers and five reused critics, and closed by a final
synchronized **5/5 ACCEPT**. Phase **3** has not started.

## Phase map

| # | Phase | Goal | Status | Exit / evidence |
|---|---|---|---|---|
| 0 | Contract + spike | Hashes, budget, initial commit, minimal preflight/trial, exit-6/display/license/Linux64 spike, archive current docs | **Done** | `artifacts/phase0/report.md`; commits `840e3f3`, `987022d`, Phase 0.1/0.2 |
| 1 | Pilot 0 | Docs-only fresh-agent baseline: `UNITY.md`, `unity/*.md`, `specs/pilot0.json`; 30–45 min; streaming transcript + stalls | **Done** | 24m13s, playable 60 fps slice, 13 stalls; `evidence/pilot0-*` |
| 1.1 | Harness smoke | Real `trial.sh --agent` model smoke in fresh HOME; leak/auth/stall proof | **Done** | `evidence/phase1.1-*`; commit `07617cd` |
| 2 | Scaffold | Zero-gameplay scaffold + 2.2 gates | **2.1 Done (5/5); 2.2 Done (5/5)** | `artifacts/phase2/phase2.1-report.md`, `review-ledger.md`; `artifacts/phase2.2/REPORT.md`, `review-ledger.md`, `MANIFEST.sha256`; merge `b36cf49`, fault acceptance `f23d27c`, stage freeze `956256b` |
| 3 | Pilot 1 | Same docs + scaffold; phase-1 probes (fence, exit 8/15/18, Safe Mode); contract if earned; archive v0 | **Pending after 2.2** | Must pass `make doctor PHASE=1`; transcript/stalls |
| 4 | Author/prune | `AGENTS.md` ≤450 B if used, spec/quality JSON, earned contract; every line cites a stall/gate (H123) | Pending | Doc bytes, H123 citations |
| 4b | Pilot 2 | If a CLI contract exists, exercise it; hash final contract + AGENTS; rerun on edits | Conditional | Contract-exercise transcript |
| 5 | Release acceptance | 3/3 primary + 1/1 second model; six native 1920×1080 state shots + 20 s clip; blind critic; 60 s human veto | Pending | Evidence manifest, p95, rubric |
| 6 | F1Z-D | One-time template decision: A/A′/B/C/D arms, 15/18/21 runs, data-only D may delete AGENTS | Pending | `trials/contested.flag`, arm hashes, A/A calibration |
| 7 | Steady state | No prose growth above ceiling; every stall becomes a check; self-hosted CI after green; optional second spec 3/3 | Ongoing | CI, doc budget, trials |

## Restart protocol (non-negotiable after the duplicate failure)

1. **One implementer per phase, as a visible T3 subagent thread.** The orchestrator plans,
   audits, integrates, and owns stage gates, but does **not** implement the stage itself.
   Critique subagents are a separate, fresh, read-only panel; never reuse an implementer as
   a critic or a critic as an implementer. Do not use an invisible native subagent without
   the owner's explicit approval.
2. Before spawning: `git worktree list`, `git status`, `ps` for Unity/build processes, and
   check active sessions. One implementer only; verify no sibling worktree after it stops.
3. Keep a visible 15-minute watchdog as a T3 scheduled task. Current recurring ID:
   `aut_25c7498b40018V2w2fvYtn1Hlk`; proof ID `aut_25c7498b0001vSbHz7x1Jz292U` (fired once).
   It logs worktree/process deviations, never spawns.
4. A phase is not done until its report/evidence is committed and five reviewers close it.
5. Do not start the next phase while an implementer or review is running.
6. Rollback is `git reset --hard <last-good>` **after** stopping all agents/processes;
   verify the tree and worktrees afterward.
7. **Review loop:** before every critique gate, invoke `skill-chooser`; it assigns one
   skill to each fresh critique subagent. Default panel: five (`be-superintelligent`,
   `be-delusional`, `be-ambitious`, `move-37`, `earn-your-tokens`); a sixth stage-specific
   skill is allowed. Critique agents are separate, fresh, read-only sessions. Round 1 audits;
   round 2 adjudicates contradictions; round 3 votes on one fix plan; the implementer applies
   one batched fix; a **new** fresh panel re-checks. Every verdict goes to a ledger. Unanimous
   ACCEPT is the gate; any contradiction or security finding reopens the loop.

For Phase 2.2 the owner approved a five-way branch split: one visible implementer per
disjoint path set, one reused critic per branch with one distinct skill, and a final
synchronized 5/5 ACCEPT round before merge. This was a stage-specific approval, not a
default; ask the owner before splitting any future stage.

## Current honest status

Phase 0/1/1.1 are real. Phase 2.1 is in the repo at `3764ac1` (5/5). Phase 2.2 was built
on five disjoint branches and closed by a final synchronized **5/5 ACCEPT**; the stage
freeze is `956256b` (merge `b36cf49`, fault acceptance `f23d27c`). `make verify`,
`play_verify`, `smoke_player`, the seven checkers, schemas and `fault_accept` exist and are
committed. The empty scaffold fails at the AC/test gate as required; `fault_accept` is
8/8 at the merged tree. Phase 3 has not started. The rolled-back Phase 2 patches remain
reference only.

Known 2.2 limits: six native state captures and real win/lose/restart require Phase 3
gameplay; the native title + named S3 failure are the empty-scaffold proof. The 30 fps
33.35 ms measurement-rounding exception is owner-signed (60 fps stays 16.7). The
development-repo `check_scope` exception for pre-existing ignored Phase 0 artifacts is
owner-accepted; a clean trial checkout passes. Token rotation is an owner action: log
values are redacted, but raw copies survive in harness-local checkpoint refs/reflog.

## Next session

Read `HANDOFF.md` first. It contains the exact repo state, delegation protocol, Phase 3
scope/entry conditions, verification commands, and the list of documents to update after
each stage. No next stage starts without an explicit owner GO.
