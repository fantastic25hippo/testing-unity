# Phase 2.1 review ledger — frozen `f76e250`

Read-only five-reviewer loop. Each round: collect verdicts, batch contradictions, send all
contradictions to all five, re-review. No code changes until the loop closes.

## Round 1

### R5 — earn-your-tokens — VERDICT: CHANGES

Contradictions:
- **C-R5-1** — `AgentCommands.Selfcheck` computes `ok` without `test_framework`, URP or pipeline
  versions (`scaffold/Assets/Editor/AgentCommands.cs:49`, reported at `:96-102`), while the report
  says it exits non-zero when the scaffold is not intact. A missing test framework leaves `ok:true`.
  Fix: include those package versions in `ok`, or narrow the claim.
- **C-R5-2** — Report says RunProbe writes atomically (`phase2.1-report.md:26-27`); code deletes the
  destination then moves the temp file (`scaffold/Assets/Scripts/RunProbe.cs:251-255`), leaving a
  window with no JSON and a `.tmp`-only state. Fix: overwrite move / `File.Replace`.

Risks (non-blocking):
- R-1 control contract comment claims WASD, Space/Enter and R are AC3-enforced; AC3 only tests arrows.
- R-2 ConfigTests checks the Renderer2D asset type, not that the active URP references it.
- R-3 AC7 does not assert `PlayerPosition` reset.
- R-4 `make check-hashes` covers docs only; scaffold/AC hashes are printed but not compared.
- R-5 `PACKAGES_LOCK` pin is shape-checked only; no comparison to the scaffold lock yet.
- R-6 C4 reads local Editor build target, not a committed setting.
- R-7 `artifacts/phase2/{editmode,playmode}.xml`, `selfcheck.json`, `console-status.json` are ignored,
  so a fresh clone has report claims without the cited evidence.
- R-8 `make new` excludes root Library/Builds/Logs/UserSettings only; `Temp/`, `obj/`, IDE folders
  can leak if the scaffold was opened.

Positives: exact 4-object zero-gameplay scene; pinned 1920×1080/windowed/InputSystem-only/Linux64
settings; Renderer2D link real; RunProbe field set matches; `make new` 65+1 files, no Library/Builds;
report honest about red AC3–AC6 and stale auth.

### R4 — move-37 — VERDICT: CHANGES

Contradictions:
- **C-R4-1** — PHASES:34 requires report/evidence committed; `.gitignore:7` ignores
  `artifacts/`, so the cited XML/JSON evidence is absent from HEAD. Fix: commit the five cited
  evidence files (or an allowlist exception) and hash them in the report.
- **C-R4-2** — `make new` copies the brief to agent-writable `games/<slug>/spec.json`
  (`scripts/new_game.sh:47`); no checker hashes it to root `specs/<slug>.json`. Fix: write and
  verify `spec.sha256`, or have `check_spec` compare game spec to root.
- **C-R4-3** — `specs/pilot0.json:17-25` gives AC1–AC7 different meanings than the hash-bound
  `AcceptanceTests.cs:47,64,83,145,158`; an ID-only `check_trace` would be a false green.
  Fix: publish a template AC manifest / semantic mapping and check it.
- **C-R4-4** — `make new` leaves `games/<slug>` untracked while strict preflight fails on dirty
  trees (`preflight.sh:697`); `.gitignore` omits `games/`. Fix: ignore generated `games/` and make
  `check_scope` inspect ignored/untracked game content, or exclude it from preflight explicitly.
- **C-R4-5** — The reported `make new SLUG=testgame` run is not reproducible from HEAD because
  `specs/testgame.json` was never committed. Fix: commit a fixture spec or rerun with `pilot0`.
- **C-R4-6** — Duplicate of C-R5-2: RunProbe delete-then-move is not atomic.

Risks: renderer wiring not checked; PlayMode asmdef all-platform vs editor-only hooks; selfcheck
versions not gated (dup R5); docs-only hash gate; AC1 exact camera/Light2D counts may fail a real
game; report date says 2026-12-10 but XML/commit are 2026-12-09Z; plan-folder status stale (needs
separate approval); `check_toolchain` manifest-vs-lock binding undefined.

### R2 — be-delusional — VERDICT: CHANGES

Contradictions:
- **C-R2-1** — Evidence ignored/absent from the frozen commit (same as C-R4-1).
- **C-R2-2** — `make new SLUG=testgame` is not reproducible from HEAD; evidence does not prove
  spec-copied/productName rewritten. Same family as C-R4-5; add `spec=yes product=<slug>` to output.
- **C-R2-3** — RunProbe delete-then-move is not atomic (same as C-R5-2 / C-R4-6).
- **C-R2-4** — Hash-bound AC set does not enforce the control contract: AC3 presses arrows only,
  AC2/AC7 call `StartRun`/`RestartRun` directly, while `GameRoot.cs:21-24` claims WASD/arrows,
  Space/Enter, and R are AC3-enforced. Fix: test both WASD and arrows, add input-driven start/restart,
  or narrow the contract and drop the false claim.

Risks: zero samples make p95 0; `frames` counts from Awake (boot offset can miss 3600); nonce optional;
AC1 exact camera/Light2D counts; C2 renderer wiring; Editor resolution could satisfy native-shot
claims; AC3 does not measure input-to-feedback latency; autostart bypasses start input.

### R1 — be-superintelligent — VERDICT: CHANGES

Contradictions:
- **C-R1-1** — evidence absent from HEAD (same as C-R4-1/C-R2-1).
- **C-R1-2** — `PACKAGES_LOCK` is never compared to the actual lock; preflight `versions.match`
  covers CLI/Editor/target only (`scripts/preflight.sh:592,617,707`). Fix in preflight or
  `check_toolchain` before 2.2.
- **C-R1-3** — Report row says `make check-hashes` "all OK" for scaffold/lock hashes, but that
  target only checks docs/prune-rule/trials (`Makefile:22-25`). Fix: add a scaffold hash manifest
  target, or relabel the row "docs hashes only".
- **C-R1-4** — Report date says 2026-12-10 UTC; evidence and commit are 2026-12-09 UTC (commit is
  2026-12-10 00:09 +0530). Fix date line.
- **C-R1-5** — `restart-baseline.md:42` rollback note says reset leaves ignored evidence but omits
  that the force-added report/baseline are tracked and deleted by reset. Fix wording.

Risks: Title-only build can pass a frames+p95-only checker; control contract not input-tested;
renderer wiring not checked; `EnterPlayModeOptions` disables domain reload with a static `Instance`;
no 15-minute watchdog record; exact one-camera/one-light counts; nonce not probe-generated/bound;
Editor resolution could satisfy native-shot claims.

### R3 — be-ambitious — VERDICT: CHANGES

Contradictions:
- **C-R3-1** — evidence absent from HEAD (same as C-R4-1/C-R2-1/C-R1-1).
- **C-R3-2** — `#if UNITY_EDITOR` compiles hooks into every interactive Editor session, not
  "batch/test-only" as `REBUILD.md:69-70` and `GameRoot.cs:144-145` claim.
- **C-R3-3** — control contract not enforced (same as C-R2-4): AC3 only arrows; Space/Enter/R
  never pressed.
- **C-R3-4** — RunProbe delete-then-move (same as C-R5-2/C-R4-6/C-R2-3).
- **C-R3-5** — console snapshot (`18:28:33Z`) predates EditMode (`18:29:32Z`) and PlayMode
  (`18:30:23Z`) runs, so it cannot prove a clean console during/after tests.
- **C-R3-6** — AcceptanceTests is writable and no `.sha256`/`check_trace` exists in 2.1; the
  "hash-bound, read-only" plan claim is unenforced until 2.2.

Risks: hooks write only `PlayerPosition` (transform/physics authority undefined); test config vs
StartRun precedence undefined; frame-count tests vs time-based gameplay; AC1 exact counts; probe
binds root in Start (first transition can be lost); default probe path; make new not reproducible;
PlayMode asmdef all-platform vs editor hooks.

## Round 1 totals

Five reviewers, all **CHANGES**. Fifteen unique contradictions after duplicate merging:
evidence commitment, selfcheck package gating, atomic probe write, writable spec copy, AC
semantics vs `specs/pilot0.json`, `games/` + strict preflight, unreproducible `make new`,
unenforced control contract, uncompared `PACKAGES_LOCK`, misleading hash row, wrong report
date, false rollback note, editor-vs-batch hooks, stale console evidence, unenforced template
hash/read-only.

Status: round 1 complete. Round 2 sends C01–C15 to all five for adjudication; risks are
borderline items to promote or leave.

## Round 2

### R1 round 2 — be-superintelligent — VERDICT: OPEN

Dispositions: C01–C03, C06–C08, C10–C12, C15 VALID-2.1; C04/C05 VALID-2.2; C09/C13/C14
VALID-2.1 but fix mechanism contested. Promoted B08 (renderer wiring) and B10 (watchdog record).
New contradiction **N-R1-1**: AC7 never asserts `PlayerPosition` reset after restart, so a game
restarting at the death spot passes.

Open items: C04, C05, C09, C13, C14, B10. Note: spec hash + semantic AC manifest are the highest
false-green risk before 2.2.

### R2 round 2 — be-delusional — VERDICT: OPEN

C01–C03, C05, C07–C13, C15 VALID-2.1; C04, C06 VALID-2.2; C14 INVALID (2.2); B07, B10, B14, B15
promoted; new **N-R2-1** (trigger-enter-only games may false-fail AC5/AC6 when player and
hazard/cell start at the same point) VALID-2.2.

### R3 round 2 — be-ambitious — VERDICT: OPEN

C01–C03, C05, C07, C08, C11–C13, C15 VALID-2.1; C04, C06, C09 VALID-2.2; C10 and C14 INVALID;
B08/B10 risks. New **N-R3-1** (same as N-R1-1: AC7 never asserts position) VALID-2.1; **N-R3-2**
(static hazard contradicts pilot0's moving hazard) VALID-2.1.

### R4 round 2 — move-37 — VERDICT: OPEN

C01–C03, C07–C13, C15 VALID-2.1; C04/C05 VALID-2.2; C06 INVALID (strict dirty is PHASE=1 only;
ignoring games blinds check_scope); C10 VALID-2.1; C14 VALID-2.1; B14/B15 promoted; B08 risk.

Round-2 split so far: C05 (2×2.1/2×2.2), C06 (2.1/2×2.2/INVALID), C09 (3×2.1/1×2.2),
C10 (3×2.1/INVALID), C13 (all 2.1, fix mechanism split), C14 (2×2.1/2×INVALID),
B07/B08/B10/B14/B15 promotion split.

### Round 3 — resolution vote

The plan is `artifacts/phase2/round2-resolution.md` (F01–F18 + deferrals).

**R1 — be-superintelligent — PLAN: CHANGES**
- F01: evidence must be `sha256sum -c` + `git ls-files --error-unmatch`, not prose.
- F05/D-pilot0: do NOT reuse pilot0 spec (AC7 = 60 fps vs manifest AC7 = restart); commit a
  template-aligned fixture spec or make `make new` reject divergent acceptance arrays.
- F08: manifest must use the same excludes as `new_game.sh` and `cd scaffold && sha256sum -c`.
- F12: assert copied hash **and** non-writable mode after copy.
- F13: post-test capture must be a failing check (grep error CS/Exception), log hashed in evidence.
- F02/F03/F04/F06/F07/F09/F10/F11/F14–F18 and deferrals ACCEPT.

**R2 — be-delusional — PLAN: CHANGES**
- F04: 2.2 `check_trace` must hash `AC-MANIFEST.json` + `AcceptanceTests.cs` against the scaffold
  manifest; never trust a game-writable manifest (empty game can map ACs to trivial tests).
- F06: make AC2/AC7 input-only; remove direct `StartRun`/`RestartRun`; specify exact Space/Enter/R.
- F11: pin `-batchmode -runTests` in verification, else the guard false-reds non-batch PlayMode.
- F12: verify the sidecar against `scaffold/MANIFEST.sha256` before copy; 0444 is not immutable.
- C06: `--ignored` misses force-added games; enumerate tracked `git ls-files -- games/<slug>` too.
- F01–F03, F05, F07–F10, F13–F18, deferrals ACCEPT.

**R3 — be-ambitious — PLAN: CHANGES**
- F04: hash `AC-MANIFEST.json` in `scaffold/MANIFEST.sha256` with a sidecar; 2.2 `check_trace`
  resolves the named method and compares against the template hash, never the game copy.
- F06: name the reset-to-Title (`TestConfigureRun`) for the Enter check, or drop Enter; run arrows
  and WASD as separate runs.
- F11: throw `InvalidOperationException` naming batch mode instead of a silent guard; force
  `-batchmode` in the test target.
- F12: sidecar must verify against the scaffold manifest, not itself; 0444 is advisory.
- F16: AC7 must use a non-zero configured start; zero lets hardcoded-zero pass.
- C06: use `git ls-files --others --ignored --exclude-standard` plus a filesystem walk.
- Other F items and deferrals ACCEPT.

**R4 — move-37 — PLAN: CHANGES**
- F05: `spec.sha256` is self-attesting; keep it out of 2.2. Commit a template-aligned fixture
  spec (not pilot0) and scope the rerun to copy mechanics; state pilot0’s semantic mismatch.
- F14: do not ignore `games/` while `check_scope` is hypothetical; exclude `games/` by pathspec
  in preflight’s dirty check, leaving it visible to `git ls-files --others`.
- F15: `check_spec` must recompute root-vs-game hashes; a game-side sidecar is provenance only.
- F18: fixed excludes miss `InitTestScene*`/Recordings residue; copy `git ls-files` tracked
  scaffold files and assert count equality.
- C06: check_scope must scan the whole tree union tracked/untracked/ignored, allowlisting
  `games/<slug>/**`, not only `games/<slug>` ignored files.
- ACCEPT F01–F04, F06–F13, F16–F17 and all deferrals.

**R5 — earn-your-tokens — PLAN: CHANGES**
- F01: add `sha256sum -c artifacts/phase2/MANIFEST.sha256` to `make check-hashes`; force-add alone
  is a claim.
- F12: assert the copied hash equals the verified scaffold-manifest entry; narrow “read-only” to
  copy-time hash + 0444 (chmod is reversible).
- F17: check the resolved active `QualitySettings.renderPipeline`, not hardcoded UniversalRP.asset.
- B10: PHASES:33 requires a 15-minute watchdog record; a 2.2 backlog cannot prove 2.1.
- F02–F11, F13–F16, F18, deferrals ACCEPT.

Round-3 result: 5/5 `PLAN: CHANGES`, no BLOCK. Corrections are compatible:
evidence live verifier; fixture spec (not pilot0); scaffold manifest exclude/sidecar rules;
input-only AC2/AC7; batch-mode named exception; copied hash + mode verified against scaffold
manifest; preflight pathspec exclusion not `.gitignore`; tracked-file copy with count equality;
whole-tree check_scope; resolved active pipeline; B10 owner decision/forward record.

## Round 4 — plan v2 vote

**R1 — be-superintelligent — PLAN: ACCEPT**
All F01–F18 and deferrals ACCEPT; B08 closed by F17; B10 WATCHDOG-NOW (covers remaining work;
2.1 gap stays disclosed). Risk: F13’s `Exception` grep could false-red on expected-exception logs.

**R2 — be-delusional — PLAN: ACCEPT (conditional on B10=WATCHDOG-NOW)**
All F items and deferrals ACCEPT; no block on empty/partial games; notes 2.1 test integrity is
copy-time-only until 2.2 `check_trace`.

**R3 — be-ambitious — PLAN: ACCEPT**
All F items and deferrals ACCEPT; B10 WATCHDOG-NOW; notes 2.2 checks remain future-only until built.

**R4 — move-37 — PLAN: ACCEPT**
All F items and deferrals ACCEPT; no second authority; B10 WATCHDOG-NOW.

**R5 — earn-your-tokens — PLAN: ACCEPT**
All F items and deferrals ACCEPT; B10 WATCHDOG-NOW; asks for a real forward log.
Round 4 result: 5/5 ACCEPT. Loop closed; fix commit `517e88e` created.

## Round 5 — post-fix verification (`517e88e`)

**R2 — be-delusional — VERDICT: ACCEPT**
F01–F18 PASS; C01–C15 RESOLVED; AC7 position RESOLVED; C04, N-R2-1, N-static-hazard remain
accepted 2.2 deferrals.

**R1 — be-superintelligent — VERDICT: ACCEPT**
F01–F18 PASS; C01–C03/C05–C15 RESOLVED; C04/N-R2-1/N-static-hazard accepted 2.2 deferrals.
Note: pilot0 refusal is not echoed in `makenew.txt`, only the report.

**R4 — move-37 — VERDICT: ACCEPT**
F01–F18 PASS; same statuses. **Security note:** committed test logs contain `-accessToken`
and `-hubSessionId`; redact before any push and amend the evidence hashes.

**R3 — be-ambitious — VERDICT: ACCEPT**
F01–F18 PASS; C01–C03/C05–C15 RESOLVED; C04/N-R2-1/N-static-hazard accepted 2.2 deferrals.

**R5 — earn-your-tokens — VERDICT: CHANGES**
F01–F18 PASS; C01–C03/C05–C15 and AC7-position RESOLVED; C04/N-R2-1/N-static-hazard accepted
2.2 deferrals. Blocking: B10 watchdog path was unquoted and the scheduled run failed; no
post-commit log line. Security: committed test logs contain `-accessToken`/`-hubSessionId`.

Round 5 result: 4/5 ACCEPT, R5 CHANGES on watchdog + redaction. Fixing both in an amended fix
commit, then round 6 focused re-check.

### Round 6 — amended `ec671e5`

**R1 — be-superintelligent — VERDICT: ACCEPT**
Tokens absent from HEAD/ancestry; proof watchdog fired at 20:18:54Z, recurring active; manifest
14 entries tracked; F01–F18 pass; report/ledger match. Note: pre-redaction blobs remain only in
harness-local `refs/t3/orchestration-v2/checkpoints/*`, not branch-reachable; avoid mirror/bundle.

**R2 — be-delusional — VERDICT: ACCEPT**
Redaction, automation proof, watchdog log, evidence hashes and F01–F18 pass. Note: old token
also existed in ignored `artifacts/phase0.5/build.log` and checkpoint refs; local build.log was
redacted (not tracked); rotate the Unity token and never mirror/bundle the checkpoint refs.

**R5 — earn-your-tokens — VERDICT: ACCEPT**
Token grep clean on reachable history; watchdog proof fired and recurring active; manifest 14/14
tracked and hashed; code byte-identical to 517e88e; B10 closed. Hygiene: rotate token; never
push/mirror amended-away or checkpoint refs.

**R3 — be-ambitious — VERDICT: ACCEPT**
Redaction, automation proof, hashes, F01–F18 and report/ledger match; only C04 and the two 2.2
test risks remain deferred. Ledger is dirty from concurrent round-6 appends; HEAD clean.

**R4 — move-37 — VERDICT: CHANGES**
F01–F18, automation, hashes and claims PASS. Open:
- SEC-1: raw token survives only in harness-local checkpoint refs/reflog + ignored
  `artifacts/phase0.5/build.log`; the build log is now redacted. Checkpoint refs are
  harness-owned and not branch-reachable; the real fix is rotating the Unity Hub token.
- W-1: report wording said 2.1 had no watchdog while manual snapshots exist; fixed to
  “no scheduled 15-minute record; manual snapshots + one-shot proof at 20:18:54Z; recurring
  due 20:32:54Z.”

Round 6 result: 4/5 ACCEPT, R4 CHANGES only on SEC-1/W-1. W-1 fixed; SEC-1 is owner rotation.

### Round 7 — final focused re-check

**R5 round 7 — ACCEPT**
W1 PASS; DOCS PASS; SEC1 ACCEPT-OWNER.

**R2 round 7 — ACCEPT**
W1 PASS; DOCS PASS; SEC1 ACCEPT-OWNER.

**R3 round 7 — ACCEPT**
W1 PASS; DOCS PASS; SEC1 ACCEPT-OWNER.

**R1 round 7 — ACCEPT**
W1 PASS; DOCS PASS; SEC1 ACCEPT-OWNER.

**R4 round 7 — ACCEPT**
W1 PASS; DOCS PASS; SEC1 ACCEPT-OWNER.

Round 7 result: **5/5 ACCEPT**. Loop closed on docs commit `02442e7`; gate fix commit
`ec671e5`. No branch-reachable token; token rotation remains an owner action. No push.
