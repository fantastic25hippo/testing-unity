# Round 1 canonical contradictions — frozen `f76e250`

Derived from R1–R5. Duplicates merged. Round 2 asks all five reviewers to adjudicate each item.
Valid items are fixed in a new commit, then re-reviewed in round 3.

## Contradictions

- **C01 — evidence not committed.** R4-1, R2-1, R1-1, R3-1.
  Plan `PHASES.md:34` requires report/evidence committed; `.gitignore:7` ignores `artifacts/`;
  `git ls-tree -r HEAD artifacts` has only the report and restart baseline. Report cites five
  ignored files. Fix: commit evidence + manifest/hashes, or declare local-only and change the gate.
- **C02 — selfcheck `ok` ignores required packages.** R5-1.
  `scaffold/Assets/Editor/AgentCommands.cs:49` computes `ok` from unity/scene/input/build only;
  test/URP/pipeline versions are reported at `:96-102` but do not gate. A missing test framework
  still returns `ok:true`.
- **C03 — RunProbe is not atomic.** R5-2, R4-6, R2-3, R3-4.
  `scaffold/Assets/Scripts/RunProbe.cs:251-255` deletes the destination then moves the temp file;
  a crash between leaves no JSON. Report `phase2.1-report.md:26` says atomic tmp+rename.
- **C04 — spec copy is an unbound cheat vector.** R4-2.
  `scripts/new_game.sh:47` copies root spec to agent-writable `games/<slug>/spec.json`; no checker
  hashes it to root `specs/<slug>.json`. PLAN.md:9 makes root spec authoritative.
- **C05 — AC1–AC7 semantics differ between spec and template.** R4-3.
  `specs/pilot0.json:17-25` defines AC1 move, AC2 five cells, AC3 hazard, AC4 zero hearts,
  AC5 five cells, AC6 restart, AC7 60 fps; `AcceptanceTests.cs` defines AC1 boot, AC2 start,
  AC3 move, AC4 hazard, AC5 lose, AC6 win, AC7 restart. An ID-only `check_trace` is a false green.
- **C06 — generated `games/` makes strict preflight dirty.** R4-4.
  `make new` writes `games/<slug>` (`scripts/new_game.sh:21`); `.gitignore` does not ignore
  `games/`; `scripts/preflight.sh:697` fails on dirty trees. Either ignore generated games and make
  `check_scope` inspect ignored content, or exclude games explicitly.
- **C07 — `make new` evidence is not reproducible.** R4-5, R2-2, R3-R7.
  Report claims `make new SLUG=testgame`; `specs/testgame.json` was never committed, so the
  command now exits 2; `makenew.txt` does not record spec/productName. Fix: commit a fixture or add
  a spec-path override, then rerun and record.
- **C08 — control contract is not enforced.** R2-4, R3-3.
  `GameRoot.cs:21-24` says WASD/arrows, Space/Enter, R are "also enforced by AcceptanceTests AC3";
  AC3 presses arrows only, AC2/AC7 call methods directly. A WASD-only game fails; a game with
  broken start/restart passes.
- **C09 — `PACKAGES_LOCK` is decorative.** R1-2.
  `unity/versions.env:4` pins a hash; `scripts/preflight.sh:592,617,707` validates shape only and
  never compares to `scaffold/Packages/packages-lock.json` or a game lock. PLAN.md:26,42 require
  the pin/match.
- **C10 — report attributes scaffold hashes to `make check-hashes`.** R1-3.
  `phase2.1-report.md:62` says `make check-hashes` all OK for the row including scaffold/lock
  hashes; `Makefile:22-25` checks docs/prune-rule/trials only. Fix: add scaffold/template/lock hash
  target or relabel the row.
- **C11 — report date is off by one UTC day.** R1-4.
  `phase2.1-report.md:3` says 2026-12-10 UTC; evidence is 2026-12-09T18:28/18:30Z and commit is
  2026-12-09 18:39Z (`2026-12-10 00:09 +0530`).
- **C12 — baseline rollback note is false about tracked files.** R1-5.
  `restart-baseline.md:42` says reset leaves ignored evidence; the report and baseline were
  force-added, so reset deletes them. Fix wording.
- **C13 — hooks are editor-only, not batch/test-only.** R3-2.
  `GameRoot.cs:144-145` uses `#if UNITY_EDITOR` while claiming "Batch/test-only"; REBUILD.md:69-70
  requires batch/test-only. Fix: test-only symbol/guard, or amend the contract to editor-only and
  say so in the report.
- **C14 — console evidence predates the tests.** R3-5.
  `console-status.json` sampled 18:28:33Z; EditMode started 18:29:32Z, PlayMode 18:30:23Z. The
  report row cannot prove clean console during/after tests. Fix: capture after tests, or scope the
  row to pre-test compile.
- **C15 — template is writable and un-hashed.** R3-6.
  Plan PLAN.md:40 says hash-bound/read-only; `AcceptanceTests.cs` is `rw-rw-r--`; `make new`
  only prints a hash and 2.1 has no `check_trace`. Fix: committed `.sha256`, verify in `make new`,
  chmod the copy read-only, and state 2.2 enforcement.

## Borderline risks to promote or leave

- **B01** — `TestSetPlayerPosition` writes only the field; transform/Rigidbody implementations won't
  move for AC4–AC6. Contract needs "hooks must synchronize the authoritative player".
- **B02** — `TestConfigureRun` vs game level setup in `StartRun`/`RestartRun`; precedence undefined.
- **B03** — frame-count waits (90/5) vs time-based hazard/cell logic; no time contract.
- **B04** — AC1 requires exactly one Camera and one Light2D; a real game may add a UI camera/light.
- **B05** — RunProbe binds GameRoot in `Start`; a game that starts in Awake loses the first transition.
- **B06** — RunProbe defaults output to persistentDataPath; smoke must pass `-probe-out`.
- **B07** — `frames` counts from Awake, p95=0 when samples=0, autostart bypasses start input, nonce
  is caller-supplied and not fresh-bound.
- **B08** — ConfigTests C2 checks Renderer2D asset type, not that `UniversalRP.asset` references it.
- **B09** — EnterPlayModeOptions disables domain reload with a static `Instance`.
- **B10** — No 15-minute watchdog record; PHASES.md:33 requires one.
- **B11** — Editor `Screen.width/height` could satisfy native-shot claims; resolution is not
  player-only.
- **B12** — C4 reads local Editor build target, not a committed setting.
- **B13** — `make new` excludes root Library/Builds/Logs/UserSettings but not Temp/obj/.idea/.vscode.
- **B14** — plan-folder status (`PHASES.md:6-8`, `EVIDENCE.md:3`) is stale; requires separate approval.
- **B15** — AC3 checks movement within 20 frames, not input-to-feedback latency named in PLAN.md:67.
