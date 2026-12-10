# Unity autonomy plan - FINAL v9

Status: 5/5 ACCEPT on D3 (AGENTS ablation). R1-R10 accepted. No open contradictions. Residual risks are listed at the end. F1Z-D is a one-time template decision, not a per-project tax.

Implementation status (2026-12-10): Phase 2.1 is at `3764ac1` (5/5). Phase 2.2
(verify/play_verify/smoke/checkers/schemas/faults) was built on five disjoint branches and
closed by a final synchronized **5/5 ACCEPT** at stage freeze `956256b` (merge `b36cf49`,
fault acceptance `f23d27c`); actual canonical player tree `63f5f7ce…`. Phase 3 has not
started. The plan contract below is unchanged; see `PHASES.md`, `REBUILD.md`, `EVIDENCE.md`,
and `HANDOFF.md` for current state and next-session protocol.

---

## 1. Contract

- **Task:** empty checkout + `specs/<slug>.json` -> agent authors a 60-second vertical slice -> `make verify` green, no human messages, GUI edits, or auth prompts. Pilot 0 is the docs-only baseline; `make verify` starts after the scaffold exists.
- **Mechanical pass (`make verify`):** exit 0; clean console since cursor; EditMode + PlayMode tests green; StandaloneLinux64 build launches 60 s and advances >=3600 frames at 60 fps (>=1800 at declared 30 fps); build-owned p95 median of 3 <=16.7 ms at 60 fps or <=33.3 ms at declared 30 fps (median-of-3 when CV >20%, all runs recorded); six state-bound shots + 20 s clip; `evidence.json` validates; every AC ID maps to a passing test in `games/<slug>/Assets/Tests/PlayMode/AcceptanceTests.cs` (zero tests = fail); game test file hash-matches the scaffold template.
- **Template acceptance (`make accept`):** 3/3 primary + 1/1 second-model confirmation on the final winning set, no human rescue.
- **Taste (`make ratify`):** blind critic mean >=3.0/4 and no dimension <2 at ship; keep patch only if +0.5 mean and no dimension -1; cap 3 iterations; 60-second human veto; 5-minute naive onboarding only for "fun/usable."
- **Kill rule:** 90 min, two hard-gate failures, or three no-gain iterations -> stop, revert, log `docs/IMPOSSIBLE.md`; diagnosis underspecified/missing-check/model-ceiling.
- **Prune rule H123:** per-line, survive only with a stall/gate citation. Doc-set: candidate vs minimal full-pass non-inferior, TTF >=20% better or equal within the A/A band, stalls not higher, probe no worse; tie -> leaner; hash before replicate 1. Required data contracts exempt.
- **Honest metric (conditional on D3):** if AGENTS survives: 450 B always-loaded (93% cut / 13.5x); per-task 3,450 B (43% / 1.76x); 4,050 B with contract (33% / 1.5x); 4,550 B with overflow (25% / 1.33x). If D3 deletes AGENTS: 100 B policy always-loaded (98% cut / 60.7x); per-task 3,100 B (51% cut / 1.96x); 3,700 B with contract (39% / 1.64x); 4,200 B with overflow (31% / 1.45x). No 10x full-lifecycle claim.

## 2. Agent-facing prose

| Path | Max | Read when | Content |
|---|---:|---|---|
| `AGENTS.md` | 450 B, conditional | always if retained | `make doctor`; `make help`; spec path; done = `make verify`; verify/accept/ratify; exit 12/cursor; `eval` privileged/local; no cloud/MCP; kill path; contract pointer if present. D3 may delete it. |
| `specs/<slug>.json` | 1.5 KB | per task | fantasy, core verb, controls, win/lose/restart, three screens, art/audio, non-goals, acceptance IDs, done-when, target_fps |
| `unity/templates/quality.json` | 1.5 KB + overflow | per task | hard gates + 0-4 anchors; overflow only under D2S |
| `unity/schemas/spec.schema.json` | 1.5 KB | checkers only | validates the brief |
| `unity/schemas/quality.schema.json` | 1.5 KB | checkers only | validates the rubric |
| `unity/versions.env` | 4 lines | scripts only | CLI 1.3.0, Editor 6000.6.12f1, StandaloneLinux64, packages-lock hash |
| `unity/cli-contract.md` | 600 B, conditional | only after a failed C2S probe | exit 8/12/15/18, Safe Mode, `--` fence, `--project-path`; authored immediately after the failed probe; counted in `docs/BUDGET`; exempt from ablation |
| `policy.json` | 100 B, conditional | only if D3 deletes AGENTS | eval privileged/local, no cloud/MCP, kill path; validated by `check_spec` |

Deleted from the agent surface: `UNITY.md`, `unity/agent-usage.md`, `unity/commands.md`, `unity/environment.md`, `unity/reference-links.md`, `unity/ship.md`, `GAME_SPEC.md`, `QUALITY_RUBRIC.md`, agent cookbook. Human-only: `docs/troubleshooting.tsv`, `docs/reference-links.md`, `docs/IMPOSSIBLE.md`, `docs/BUDGET` + `.sha256`, `README.md` <=20 lines, `refs/<slug>/*.png`.

**Minimal (defined once):** `AGENTS.md` + `specs/<slug>.json` + `unity/templates/quality.json` + schemas + `unity/versions.env`. No "AGENTS-only" fallback exists.

## 3. Executable layer

| Artifact | Enforces |
|---|---|
| `Makefile` | `doctor, bootstrap, new, open, test, play, build, verify, accept, trial, ratify, onboard, fault_accept, calibrate, ablate, kill, help` |
| `scaffold/` | zero-gameplay project: settings, empty scene, camera/light, input, test asmdef, Pipeline, `AgentCommands.cs`, `RunProbe.cs` |
| `scaffold/Assets/Tests/PlayMode/AcceptanceTests.cs` | template; `make new` copies to `games/<slug>/...`; hash-bound, read-only |
| `make new SLUG` | copies scaffold + spec into `games/<slug>/`; no playable content; refs human-only |
| `scripts/preflight.sh` | HEAD, auth, license, Editor, Linux64 module, display, 80 GB or concurrency cap 2, tools, loopback, clean tree, `versions.env` match |
| `scripts/bootstrap.sh` | idempotent create/pin/Pipeline; no cloud |
| `scripts/verify.sh` | calls test (closed), build (batch), play (live), smoke_player, every checker; waits for `Build Finished, Result: Success` + provenance because `unity build` returns asynchronously; a failing checker fails verify |
| `scripts/play_verify.sh` | Play mode, six state-bound shots, 20 s clip, console since cursor |
| `scripts/smoke_player.sh` | launches build `-logFile`, waits 60 s / >=3600 frames (>=1800 at 30 fps), reads `RunProbe.cs` JSON into `evidence/runtime.json`, connects `unity --runtime <name>`, captures |
| `scripts/check_evidence.py` | schema, timestamps, test XML, nonce/frame count, exit codes, build p95 median, AC traceability, target_fps threshold |
| `scripts/check_docs.sh` | `docs/BUDGET` with/without AGENTS rows; per-file + total ceilings; `.sha256` against HEAD; active ceiling; growth above baseline requires equal deletion; contract/overflow counted |
| `scripts/check_spec.py`, `check_quality.py` | schema + AC completeness; `evidence/agreement.json`; `policy.json` if AGENTS deleted |
| `scripts/check_trace.py` | reads `games/<slug>/Assets/Tests/PlayMode/AcceptanceTests.cs`; hash-matches template; every AC ID passing; zero tests fail |
| `scripts/check_scope.sh` | diff confined to `games/<slug>/`; harness hash stable; negative-control rejects out-of-scope/cloud without AGENTS |
| `scripts/check_toolchain.sh` | `versions.env` matches `ProjectVersion.txt`, `unity --version`, `Packages/manifest.json` |
| `scripts/probe_recovery.sh --phase 0|1` | phase 0: exit 12, wrong `--project-path`, `status: informational`; phase 1: missing `--` fence, exit 8/15/18, Safe Mode, `status: contract_trigger` only after preflight green + scaffold |
| `scripts/trial.sh` | pinned `git archive` of the agent surface (Pilot 0 docs-only: `UNITY.md`, `unity/*.md`, `specs/pilot0.json`; no `Makefile`/scripts/scaffold/planning paths), controlled env with explicit model path, neutral prompt, streaming transcript + output-gap stall detector; pilot 0 no scaffold/faults |
| `scripts/fault_accept.sh` + `faults.json` | one-time 8/8 attribution, hash-bound; faults built unconditionally after scaffold; only scaffold content stall-gated |
| `scripts/critique.py --paired` | two independent critics; `evidence/agreement.json` |
| `scripts/accept_patch.py` | +0.5 keep rule; no dimension -1 |
| `scripts/calibrate.py`, `ablate.py` | A/A'/B/C/D arms; identity hash docs+prompt+harness+model; max 15/18/21; D3; paired D with/without contract |
| `scripts/kill.sh` | revert + log + kill date |
| `.github/workflows/unity.yml` | deferred until local 3/3; self-hosted |

## 4. Quality loop

- `spec.json` fixes intent; `quality.json` turns craft into hard gates + 0-4 anchors; overflow only under D2S (two critics, per-dimension <=0.5, mean gain >=0.5 or non-overlapping 90% CI, >=3 games, equal deletion).
- Agent launches the build, captures six state-bound frames + 20 s clip; stills not proof.
- Self-score advisory; blind critic decides. Ship no dimension <2; patch +0.5 mean, no dimension -1; cap 3 iterations.
- Machine proxies: 60 s / >=3600 frames (>=1800 at 30 fps), non-blank variance, input->feedback latency via `InputTestFixture`, win/lose reachable, build p95 target.
- Human: 60-second blind veto after evidence sealed; 5-minute naive onboarding only for "usable/fun."

## 5. Isolation and evidence

- Controlled env, not clean machine: `env -i` with `PATH`, fresh `HOME` seeded with CLI auth/editor config, `DISPLAY`, `XAUTHORITY`, `XDG_RUNTIME_DIR`, `DBUS_SESSION_BUS_ADDRESS`; license and read-only package cache; Unity/CLI licensing and Pipeline loopback only; the agent model endpoint is explicitly allowlisted and logged; other host services are out of scope; no network-off claim when the model is remote.
- No global Unity skills, no OptMem, no parent session; leak audit invalidates a run.
- Pinned `git archive` at one commit; exclude `Library/`, `Builds/`, transcripts, `refs/`; archive legacy current docs at Phase 0 as `trials/arms/current/` unconditionally.
- Evidence binds run ID, git SHA, exit codes, nonce, frame count, PID/mtimes, NUnit XML, build p95 (all 3), shot hashes, target_fps. Cooperative fabrication out of scope.
- Disk: 80 GB free or cap 2 concurrent Libraries; measure one built `Library/`, multiply by concurrency, require max +10%.

## 6. Phases

0. **Contract + spike:** hash `docs/prune-rule.sha256`, `docs/BUDGET` + `.sha256` (with and without AGENTS rows; conditional contract 600 B and overflow 500 B pre-registered), initial commit, minimal `make trial`/`doctor`, exit-6/display/license/Linux64 spike; phase-0 probes (exit 12, wrong path, informational); archive current docs as `trials/arms/current/`; no scaffold.
1. **Pilot 0:** docs-only baseline tarball (`UNITY.md`, `unity/*.md`, `specs/pilot0.json`), isolated fresh agent, 30-45 min; streaming transcript + output-gap stalls; no `Makefile`/scripts/scaffold/faults and no `make verify` claim.
2. **Scaffold:** build `scaffold/`, `make new`, preflight, split verify, `smoke_player`, `faults.json` unconditionally; mandatory fault 8/8; only scaffold content stall-gated.
3. **Pilot 1:** same docs + scaffold; phase-1 probes (fence, exit 8/15/18, Safe Mode); author contract immediately after any contract_trigger, before the next pilot; archive `trials/baselines/v0/` and hash.
4. **Author/prune:** `AGENTS.md` <=450 B if used, spec/quality JSON, contract if earned; every line cites a stall/gate; H123.
4b. **Pilot 2:** if `unity/cli-contract.md` exists, exercise it; evidence hashes the final contract + AGENTS; rerun if Phase 4 edits either.
5. **Release acceptance:** 3/3 primary + 1/1 second model on the final winning set; six shots + 20 s; blind critic; 60-second veto; optional onboarding.
6. **F1Z-D (one-time template decision):** arms A=candidate, A'=identical copy, B=minimal, C=current, D=data-only (spec + quality + schemas + versions + any earned contract; no AGENTS). `trials/contested.flag` required whenever any non-data prose is retained, including AGENTS; absent flag -> only D may ship. Identity `hash(A)=hash(A')`, `hash(A)!=hash(B)`, arm_identity hashes docs+prompt+harness+model. Runs: no contract = 15 normal (A3+A'3+B3+C3+D3), 18 with fresh A', 12 if C unavailable and no 3x3; contract = add D-without-contract 3, so 18 normal, 21 fresh, 15 no C. D passes only 3/3, TTF within band, stalls not higher, probe no worse, blind critic >=3.0/4, equal/lower bytes; then delete AGENTS only after safety/entry lines move to `make doctor`/`make help` output and `policy.json` <=100 B, validated by `check_spec`; negative-control rejects out-of-scope/cloud without AGENTS. If D fails, AGENTS earns 450 B. If D wins, rerun release 3/3 + 1/1 on D. No per-project 9-run.
7. **Steady state:** no growth above the active ceiling without equal deletion; every stall becomes a check; self-hosted CI after green; optional second spec 3/3 (no doc edits) for any generalization claim.

## 7. Honest floor

- AGENTS conditional: 450 B retained -> 13.5x always-loaded / 1.76x per-task; deleted by D3 -> 100 B policy / 1.96x per-task. No 10x full-lifecycle claim.
- Docs cannot supply fun, feel, art direction, scope, difficulty, machine state, or guarantee they were read; spec + rubric + build capture + blind critic + 60-second veto compensate; fun stays human.
- Trial proves the 8-fault + acceptance surface, not unknown-unknowns; "clean repo, controlled env," not clean machine. The agent's model path is explicit: a remote model runs outside the netns against the extracted checkout, or a loopback model server is used; do not claim network-off when the model is remote.

## Acceptance record

- R1-R10: accepted 5/5.
- R6/D3: accepted 5/5. D3 is mandatory before retaining AGENTS; data-only must earn or delete it.
- Residual risks accepted: single-spec overfit; small-n inference; 1/1 second-model is a breakage check; 60-s veto is not proof of fun; controlled env is not clean machine; p95 is local; 7 probes are enumerated; D3 adds 3-6 runs and 1-2 h; cooperative fabrication out of scope.
