# Agent E — scope, faults, evidence manifests (2.2-BR-E-R1 fixes)

**Synthetic disclaimer:** everything under `fixture-sample/` and every fixture
mentioned in the logs is generated for checker self-tests only. It is not a
game, not gameplay, not a Unity run, and not acceptance evidence.

## Owned files

| Path | Purpose |
|---|---|
| `scripts/check_scope.sh` | Whole-tree gate: worktree + index-only (staged) + untracked + ignored files, non-H index flags, filesystem backstop; allowlist only `games/<slug>/**`; harness pin (`--baseline`/`SCOPE_BASELINE`, default `HEAD`); game symlink escape rejection (game root target allowed) |
| `scripts/faults.json` | Label + valid-fixture description + exactly 8 mandated faults + scope negative controls |
| `scripts/fault_fixture.py` | Generates the clearly-labelled synthetic mini-repo (scaffold copy, spec, evidence, git commit) |
| `scripts/seed_fault.py` | Applies exactly one named mutation to a fresh fixture copy |
| `scripts/fault_accept.sh` | Verifies the committed hash-bound accepted record; otherwise runs the real 8/8 (or `--selftest`, `--verify-only`, `--reaccept`); `--repo` now moves the default accepted path too; capability-detects `check_evidence --allow-synthetic` |
| `scripts/check_manifests.sh` | Phase 2.1 checks kept; Phase 2.2 `MANIFEST.sha256` live-checked + every entry tracked + no tracked unlisted evidence; raw `-accessToken`/`-hubSessionId` detection across **all** tracked files (values withheld) |
| `scripts/gen_phase2_2_manifest.py` | Post-merge generator; fails on any symlink (file/dir/dangling), `.tmp` residue, non-regular files, untracked entries; excludes only the exact output manifest |
| `artifacts/phase2.2/faults/**` | This evidence directory only (no top-level `REPORT.md`/`MANIFEST.sha256`) |

## Review round 2.2-BR-E-R1 fixes

- **E1 (High):** added the `git diff --cached <baseline>` view so index-only
  staged edits whose worktree was restored are caught; added stage-edit/
  restore-worktree and stage-new/delete-worktree repro cases to both the
  selftest and the full-clone scope test. Also rejects non-H index flags
  (assume-unchanged/skip-worktree) outside the game.
- **E2 (Low):** a game-root symlink target (`games/<slug>/self -> .`) is now
  allowed; escape targets still fail.
- **E3 (Medium):** manifest generation walks without following symlinks, fails
  on symlinked files/dirs and dangling links before any `is_file()` check, fails
  on `.tmp` residue, includes nested `MANIFEST.sha256` files, and excludes only
  the exact output path.
- **E4 (Low):** token scanner now scans **all tracked files**, not just
  `artifacts/`; prose-only mentions still pass, raw values fail with the value
  withheld.
- **E5 (Low):** `--repo` now moves the default `unity/faults.accepted.json`
  path; an explicit `--accepted` still wins. Verified with default, `--repo`,
  and explicit-override path tests.
- **M8 (optional):** `check_manifests.sh` now compares tracked
  `artifacts/phase2.2` files against `MANIFEST.sha256` and fails on extras.

## Results (this branch)

| Check | Result | Evidence |
|---|---|---|
| `bash scripts/fault_accept.sh --selftest` | exit 0, **62/62** checks, `all_ok=true` | `selftest.log`, `selftest.json` |
| Fixture generation | exit 0, 358 files, git tree clean | `selftest.log` |
| Eight mutations applied narrowly | 8/8 structural assertions pass | `selftest.log`, `selftest.json` |
| `check_scope.sh` on temp full stage clone | **13/13** cases OK: clean/in-game/Library/game-root symlink pass; tracked, staged-edit, staged-new, assume-unchanged, untracked, ignored, symlink-escape, pinned committed drift fail | `scope-test.log`, `scope-test.json` |
| `check_manifests.sh` on stage tree | exit 0 (no 2.2 manifest yet, by design) | `check-manifests.log` |
| Phase 2.2 manifest verification | pass on matching tree; fail on tamper, raw token in/outside artifacts, prose pass, untracked entry, tracked-but-unlisted entry | `check-manifests.log` |
| `--repo`/`--accepted` defaults | default repo path, `--repo`-moved path, explicit override all resolved correctly (exit 1 = missing record, expected) | `fault-accept-paths.log` |
| `gen_phase2_2_manifest.py` | pass on tracked evidence; nested manifest listed; fail on `.tmp` residue, symlinked dir, dangling link, symlinked output, untracked evidence | `gen-manifest.log` |
| Real 8/8 fault attribution | **pending A/D merge**; this branch lacks the four checkers | `fault-table.md` |

The full 8/8 needs A's `check_toolchain.sh` and D's `check_trace.py`,
`check_evidence.py`, `check_spec.py`, `check_quality.py`, plus
`unity/templates/quality.json` and schemas.

A pre-merge dry run in a temp clone with read-only copies of the then-current
A/D WIP checker files (not merged, not committed) reached **8/8 plus all three
scope controls**; the baseline passed trace, toolchain, evidence, spec and
quality. That is a readiness signal only: the gate is the post-merge
`make fault_accept` against the merged files, and the committed
`unity/faults.accepted.json` is not written on this branch.

When D's F8 `check_evidence --allow-synthetic` exists, `fault_accept.sh`
appends it for the clearly-labelled synthetic baseline; the flag is
capability-detected from the checker source, so the current no-flag WIP still
runs. The final post-merge `--reaccept` is the proof.

## Merge checklist — cross-branch conditions (do not edit A/B/C/D files)

- **M1:** A's `verify.sh` must export `PYTHONDONTWRITEBYTECODE=1` for every
  Python checker invocation. `check_evidence` imports `check_trace`; otherwise
  `scripts/__pycache__` appears and the whole-tree scope gate correctly rejects
  it. `fault_accept.sh` sets this for its own runs. (A is fixing.)
- **M2:** A trial extract without `.git` is fail-closed by design. Phase 3's
  runner must `git init/add/commit` the pinned tree or supply a
  harness-manifest fallback. Not a 2.2 file fix. (Phase 3 condition.)
- **M3:** A's `verify.sh` should pass the stage-freeze SHA via
  `SCOPE_BASELINE`/`--baseline`; default `HEAD` catches all uncommitted edits
  but not committed drift. (A is fixing.)
- **M4:** Post-merge task (E): `bash scripts/fault_accept.sh --reaccept`,
  commit `unity/faults.accepted.json` clean, then
  `bash scripts/fault_accept.sh --verify-only`. Any later checker/fault edit
  invalidates the hash and requires a fresh reaccept + commit.
- **M5:** A's `check_toolchain.sh` must reject `activeInputHandler != 1`
  (`legacy_input_mode`/S4). The pre-merge WIP check did reject `0`; keep it.
  (A is being told.)
- **M6:** `doctor`/`preflight` write artifacts outside the scoped tree; for
  Phase 3/trial runs they must write under `games/<slug>/` or be run before/
  outside the scope gate. (Phase 3 condition.)
- **M7:** the synthetic fixture needs local `ffmpeg` (20 s clip) and a compiler
  (`gcc`/`cc`, or `/bin/true` fallback) for the ELF stub. Both exist in the
  current environment; this dependency is fixture-only, not `make verify`.
- **S6 residual:** `no_input_fixture` is rejected through the hash-bound
  template mismatch (`[hashes]`), not an explicit S6 marker in D's current
  `check_trace`. That is a defensible proxy: a fake no-input suite cannot
  hash-match the scaffold template. `fault_accept` records the named checker's
  exit and any S-code it prints; the S1/S3/S4/S6/S8/S11/S13 mapping lives in
  `scripts/faults.json`. If D adds a cheap explicit S6 marker check later,
  attribution becomes direct without changing this fixture.

## Resume protocol after merge

```bash
# 1. Full 8/8 against the merged checkers; writes the accepted record.
bash scripts/fault_accept.sh --reaccept

# 2. Inspect and commit the record with the rest of the stage.
git add -f unity/faults.accepted.json
git commit -m "Phase 2.2: fault acceptance 8/8"

# 3. Any later no-op run must pass without rerunning 8/8.
bash scripts/fault_accept.sh --verify-only

# 4. After all five branches and evidence are final, the orchestrator
#    (not an implementer) generates the top-level manifest:
python3 scripts/gen_phase2_2_manifest.py
git add -f artifacts/phase2.2/MANIFEST.sha256
make check-hashes
```

If a checker later changes, its hash changes; `fault_accept.sh` fails the
committed record and requires a fresh `--reaccept` + commit. That is intended.
The record must also be tracked and clean: an uncommitted rewrite of
`unity/faults.accepted.json` is rejected, so a changed checker cannot silently
re-bless itself.

The hash covers the four fault files, every checker plus `gate_lib.sh`,
the schemas/template, `unity/versions.env`, `specs/fixture.json` and
`scaffold/MANIFEST.sha256`.

## Fixture contract the checkers must meet

The fixture follows the shared Phase 2.2 layout and the plan vocabulary:

- `verify-meta.json`: `schema, slug, spec_sha256, git_head, run_id, nonce,
  status=passed, started_at_utc, finished_at_utc, exit_codes
  {test,build,play,smoke}=0` plus the platform fields.
- `tests/{editmode,playmode}.xml`: NUnit `<test-case>` names are the exact
  methods from `AC-MANIFEST.json` (`AC1_SceneBootContract` …
  `AC7_RestartResetsTheRun`), with `start-time`/`end-time`; `tests/tests.json`
  reports `status=passed`.
- `build/`: `build.log` contains `Build Finished, Result: Success`;
  `build.json` carries status/target/artifact/sha256/size; `provenance.json`
  has `outcome=success`, `exitCode=0`, `result=Success`, `editor` version,
  `batch_mode=true` and the artifact hash; `artifact.json` has
  path/sha256/bytes; the artifact is a real ELF stub.
- `play/play.json`: `passed=true`, `player.{run_id,nonce}`, native block
  1920×1080/fullscreen=false, probe editor=false/native=true, `target_fps`.
- `play/captures.json`: `passed=true`, `editor=false`, `upscaled=false`,
  `native=true`, `required.states` in checker order
  `title, play, win, lose, restart_play, restart`, entries with
  `state/file/width/height/native/editor/sha256`, and `clip` with
  `valid=true`, `duration_seconds=20`.
- `play/runprobe.json`: player probe (`editor=false`, 1920×1080, nonce);
  `play/live.json`: live-Editor record (`editor=true`, `passed=true`).
- `smoke/runN.json`: RunProbe-shaped player probe with nested `stats`
  (`samples>0`, `samples_dropped=0`, `frames/play_frames >= target_fps*60`,
  `play_seconds >= 59`, `p95_ms`, `fps`), `final=true`, `nonce_present=true`,
  `play_entries=1`, `run_serial=1`, exactly one Play transition.
- `smoke/runN.meta.json`: `run_id/nonce/probe_sha256`, autostart=false,
  `input_method=xtest-space`, `focus_ok/input_sent=true`, launch time.
- `smoke/smoke.json`: `status=passed`, `p95_median_ms` matching the three
  recomputed p95s, `threshold_ms`, `thresholds`, `target_fps`, `spec_sha256`.
- `specs/fixture.json`: the six Phase 2.2 fields; `acceptance_environment` is
  the string `StandaloneLinux64` (the Phase 2.2 schema pins it).

If the merged D schema uses a different shape, that is the integration contact
point. The fixture is the only thing to adjust; no real evidence is touched.

## Commands actually run (exit codes)

```text
python3 scripts/fault_fixture.py --repo . --out /tmp/opencode/phase2.2-e2/fixture   # 0
bash scripts/fault_accept.sh --selftest --work /tmp/opencode/phase2.2-e2/work        # 0 (62/62)
bash /tmp/opencode/phase2.2-e2/scope-test.sh                                         # 0 (13/13 cases)
bash scripts/check_manifests.sh                                                      # 0
bash /tmp/opencode/phase2.2-e2/manifest-test.sh                                      # 0 (all expected)
bash /tmp/opencode/phase2.2-e2/gen-test.sh                                           # 0 (all expected)
bash scripts/fault_accept.sh --verify-only                                           # 1 (missing record, expected)
bash scripts/fault_accept.sh --repo /tmp/.../fake-repo --verify-only                 # 1, path moved correctly
bash scripts/fault_accept.sh --repo ... --accepted /tmp/.../custom.json --verify-only # 1, override correct
```

## Limits / handoff notes

- No Unity was started; no auth was needed. No game/build/library was created
  inside the repo worktree.
- The real 8/8 execution path was dry-run end-to-end against temporary,
  clearly-labelled checker doubles in `/tmp` (not committed, not evidence) and
  against read-only copies of the then-current A/D WIP checkers. That proves
  fixture/seed/checker/acceptance plumbing and pre-merge compatibility only;
  no real 8/8 acceptance record is committed. The mandated 8/8 must still run
  against the merged checkers.
- The fixture uses a synthetic ELF stub and synthetic JSON/PNG/MP4 only; it is
  never launched and never claimed as a player run.
- `check_scope` defaults its harness pin to `HEAD`. It catches every
  uncommitted worktree/staged edit; a runner that permits commits must pass the
  stage-freeze SHA via `--baseline` (tested: committed drift passes with
  `HEAD`, fails with the pin).
- `check_scope` fails closed when the repo has no git metadata; see M2.
- `unity/faults.accepted.json` is intentionally **not committed** on this
  branch: there is no real 8/8 run to attest yet (M4).
- No push, no merge, no PR.
