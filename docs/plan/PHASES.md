# Unity autonomy plan — phase map

This folder preserves the plan and rebuild notes **outside** the code repo. The repo
`/home/sahil/Desktop/games/AI(games)/testing-unity` is currently at:

- **HEAD:** `3764ac1` — Phase 2.1 post-audit fix + final ledger
- **Tree:** clean; `main...origin/main [ahead 5]`; no project push
- **Present:** `scaffold/` (70 source files) and tracked `artifacts/phase2/` evidence
- **Absent:** `games/`, `scaffold/Library/`, `scaffold/Logs/`, sibling worktree, Unity processes

Phase 2 was rolled back once (duplicate implementer). Phase **2.1** has since been rebuilt
fresh and closed by a seven-round five-reviewer loop (5/5 ACCEPT). Phase **2.2** is not built.

## Phase map

| # | Phase | Goal | Status | Exit / evidence |
|---|---|---|---|---|
| 0 | Contract + spike | Hashes, budget, initial commit, minimal preflight/trial, exit-6/display/license/Linux64 spike, archive current docs | **Done** | `artifacts/phase0/report.md`; commits `840e3f3`, `987022d`, Phase 0.1/0.2 |
| 1 | Pilot 0 | Docs-only fresh-agent baseline: `UNITY.md`, `unity/*.md`, `specs/pilot0.json`; 30–45 min; streaming transcript + stalls | **Done** | 24m13s, playable 60 fps slice, 13 stalls; `evidence/pilot0-*` |
| 1.1 | Harness smoke | Real `trial.sh --agent` model smoke in fresh HOME; leak/auth/stall proof | **Done** | `evidence/phase1.1-*`; commit `07617cd` |
| 2 | Scaffold | Zero-gameplay scaffold + 2.2 gates | **2.1 Done (5/5 review); 2.2 Pending** | `artifacts/phase2/phase2.1-report.md`, `review-ledger.md`, manifests; gate commits `ec671e5`, `02442e7`, `3764ac1` |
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

## Current honest status

Phase 0/1/1.1 are real. Phase 2.1 was rebuilt fresh and is in the repo at `3764ac1`; its
five-reviewer loop closed 5/5 after the evidence, AC-contract, manifest, `make new`, lock-pin,
watchdog and log-redaction fixes. Phase 2.2 (verify/play_verify/smoke/checkers/faults) is
**not** built, so `make verify` does not exist yet. The rolled-back Phase 2 patches remain
reference only.

Known deferred 2.2 items: root↔game spec hash, whole-tree `check_scope`, trigger/motion test
fixtures, plus the risk backlog in the Phase 2.1 report. Token rotation is an owner action:
log values are redacted, but raw copies survive in harness-local checkpoint refs/reflog.

## Next session

Read `HANDOFF.md` first. It contains the exact repo state, delegation protocol, Phase 2.2
scope/exit criteria, verification commands, and the list of documents to update after each
stage. No next stage starts without an explicit owner GO.
