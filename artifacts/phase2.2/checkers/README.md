# Phase 2.2 data checkers and schemas (Agent D)

Scope: spec/quality schemas, `specs/fixture.json` 2.2 fields, and the four data
checkers. No Unity was run, no gameplay or Phase 3 work was added. Synthetic
fixtures below are **checker self-tests only** and never acceptance evidence.

## Delivered files

| File | Purpose | Size cap |
|---|---|---|
| `unity/schemas/spec.schema.json` | brief schema; requires the six 2.2 fields, `additionalProperties: false` | 1,500 B (1,411 B) |
| `unity/schemas/quality.schema.json` | rubric schema: 1/4 scale, hard gates, 5 anchors per dimension | 1,500 B (1,014 B) |
| `unity/templates/quality.json` | hard gates + four 0-4 anchor dimensions | 1,500 B (824 B) |
| `specs/fixture.json` | 2.2 fields added; AC1-AC7 meanings unchanged vs `AC-MANIFEST.json` | 1,500 B (1,223 B) |
| `scripts/check_trace.py` | scaffold-manifest hash binding, method resolution, AC pass trace | n/a |
| `scripts/check_spec.py` | schema, brief/AC completeness, root<->game spec hash | n/a |
| `scripts/check_quality.py` | rubric schema + exact AC coverage; critic agreement is Phase 5 | n/a |
| `scripts/check_evidence.py` | shared evidence layout/integrity + `evidence.json` aggregate | n/a |

`specs/pilot0.json` is untouched. `check_spec` prints `SKIP historical
specs/pilot0.json` (exit 0) only for that exact tracked file while its AC
meanings diverge from `AC-MANIFEST.json`; `make new` already refuses it with
exit 2.

## Fixed interfaces

```bash
python3 scripts/check_trace.py --game GAMES/<slug> --spec specs/<slug>.json \
  --xml GAMES/<slug>/evidence/tests/playmode.xml --scaffold scaffold
python3 scripts/check_spec.py --spec specs/<slug>.json --game GAMES/<slug>
python3 scripts/check_quality.py --quality unity/templates/quality.json --spec specs/<slug>.json
python3 scripts/check_evidence.py --game GAMES/<slug> --spec specs/<slug>.json \
  --evidence GAMES/<slug>/evidence [--allow-synthetic]
```

`--allow-synthetic` is off by default. Real acceptance evidence must not contain
`"synthetic": true`; the self-tests opt in explicitly.

Exit codes: `0` pass (or explicit pilot0 SKIP), `1` named gate failure, `2`
usage/IO error. Each checker prints `checker: FAIL` plus `[gate]` lines on failure.

## What each checker enforces

### `check_trace`

- Hashes the game copy of `Assets/Tests/PlayMode/AcceptanceTests.cs` and
  `AC-MANIFEST.json` against **`scaffold/MANIFEST.sha256`**. The game's
  `MANIFEST.sha256`, the copy-time `.sha256` sidecar and any game-writable
  manifest are never used for pass/fail. A symlink or edited copy fails
  `[hashes]`.
- Reads the AC mapping from the hashed scaffold copy; each method must appear
  exactly once as `public IEnumerator <method>(` in the hashed template.
- Requires each spec AC `check` string to equal the AC-MANIFEST `means` (so
  AC1-AC7 semantics are bound, not just IDs).
- Parses the PlayMode NUnit XML: all seven named methods must appear exactly
  once, pass, and the run must be `Passed`. Zero test cases fails
  `[zero-tests]`; any failing/skipped case fails `[ac-pass]`.

### `check_spec`

- Validates the brief against `unity/schemas/spec.schema.json`.
- Rejects a missing `target_platform` by name; requires
  `StandaloneLinux64`, 1920x1080, `InputSystem`, 60/30 fps, and an artifact
  under `Builds/` with no traversal.
- Requires the full brief (title/fantasy/core verb/controls/hearts/win/lose/
  restart/screens/art/audio/non-goals/done-when). `title`, `fantasy`, `win` and
  `lose` must be non-empty prose; `controls` must name non-empty `move`, `start`
  and `restart`; `screens` must list at least three screens. Exact AC1-AC7
  semantics vs `AC-MANIFEST.json` are required.
- Recomputes `sha256(root spec)` and `sha256(game/spec.json)` itself and
  requires equality. A `game/spec.sha256` is reported as provenance only and
  never used for pass/fail.

### `check_quality`

- Validates the rubric against `unity/schemas/quality.schema.json`.
- Requires the six machine hard gates (`acceptance_ids_all_pass`,
  `runtime_60s_at_target_fps`, `build_p95_within_target`,
  `six_native_1920x1080_state_captures`, `clip_20s`,
  `exactly_one_play_entry`), >=3 dimensions, and exactly five anchors (0-4)
  per dimension.
- Requires `quality.acceptance` to equal the spec's acceptance IDs exactly.
- **Does not require critic agreement.** Blind-critic mean/`agreement.json`
  belongs to Phase 5 `make accept`, not this structural checker.

### `check_evidence`

Fixed layout under `$GAME/evidence` (all required):

```
verify-meta.json                      # optional during A's check phase fallback
tests/editmode.xml tests/playmode.xml tests/*.log [tests/tests.json]
build/build.json build.log build-response.json provenance.json artifact.json
play/play.json captures.json live.json runprobe.json clip.mp4
play/captures/{title,play,win,lose,restart_play,restart}.png
smoke/run1.json run2.json run3.json run1.meta.json run2.meta.json run3.meta.json smoke.json
```

Accepted producer shapes (the synthetic fixture mirrors them):

- `verify-meta.json` (A): either `exit_codes`/`exits` (test/build/play/smoke
  aliases) or `phases[{name,exit,status}]`, plus `started_at_utc`/
  `finished_at_utc` and `status: passed`. `run_id`/`nonce` are optional.
  Because A's `verify.sh` currently writes this file only at finalize, a missing
  file during `check_evidence` is a NOTE fallback: the window/status come from
  `tests/tests.json`, `build/build.json`, `play/play.json`, `smoke/smoke.json`.
- `build.json` (A): `status: success`, `cli_exit: 0`, `marker` success,
  `artifact`, `artifact_sha256`, `artifact_size`, `target`, timestamps,
  `git_head`/`source_revision`. `build.log` must be non-empty and contain the
  success marker; `build.json.marker` is a secondary consistency check. At
  least one parseable build time is required from build.json or
  provenance.json. `provenance.json` accepts Unity CLI `outcome: success`,
  `exitCode: 0`, `build.target`/`build.outputPath`, `editor.version`,
  `source.revision`. `artifact.json` may use `relative_path`/`path` and
  `sha256`/`size`.
- `play/play.json` (B): `passed: true`, `failure: null`, timestamps, `player`
  `run_id`/`nonce`, `native.required_width/height=1920/1080` and
  `fullscreen: false`, `probe.editor=false`, `probe.native=true`,
  `target_fps`, `exit_code`. `play/runprobe.json` must be a final player probe
  (`editor=false`, `batch_mode=false`, `final=true`, `nonce_present=true`),
  `play_entries >= 1`, and its `run_id`/`nonce` must match `play.json`.
  `captures.json` (B) may carry `passed`, `required`, per-capture
  `path`/`sha256`/`width`/`height`/`present`/`valid`; explicit
  `editor: false` + `native: true` are accepted but not required when the
  player probe/native block binds the set. Absolute capture paths are
  supported only inside the game directory. All six capture images must have
  distinct sha256 values; `checks.no_duplicates=false` or a non-empty
  `duplicate_groups` fails. `live.json` must be a successful live GUI Editor
  record (`passed: true` and `editor=true` or `editor.gui=true`).
- `smoke/runN.json` (C): a raw RunProbe document; `runN.meta.json` must bind
  `run_id`, `nonce`, `probe_sha256`, `autostart: false`,
  `input_method: xtest-space`, `focus_ok: true`, `input_sent: true`,
  `launch_utc`. `samples_dropped` must be exactly 0; sustained fps is computed
  from `play_frames/play_seconds` and must be >=90% of target. `smoke.json`
  may use `status: pass`/`ok: true`/`failures: []`, `p95_values_ms`,
  `p95_median_ms`, `thresholds.max_p95_ms`, `target_fps`, `spec_sha256`.

Named rejection gates:

- `[layout]` missing files / six captures.
- `[zero-tests]` zero EditMode/PlayMode cases; `[tests]` failing case or suite.
- `[ac-trace]` check_trace failure (hash edit, AC fail, zero tests).
- `[build]` empty `build.log`, missing success marker, failed build, compiler
  errors, bad provenance target/editor.
- `[artifact]` missing/non-ELF artifact, path escape, hash or size mismatch.
- `[nonce]` empty/short nonce, meta/probe mismatch, reused smoke nonces,
  verify-meta/build mismatch when a verify nonce exists.
- `[editor]` editor=true player probe, live-set not bound to a standalone
  player, captures.json editor/upscale.
- `[resolution]` any player probe/capture not native 1920x1080.
- `[upscaled]` explicit upscaled flag or Editor/Game-view source.
- `[zero-samples]` zero frame samples.
- `[short-play]` <3,600 play frames (1,800 at 30), <59.0s, sustained fps
  below 90% of target, zero play entries/transitions/run_serial.
- `[p95]` zero/implausible p95 or median-of-3 over 16.7 ms at 60 fps /
  33.35 ms at 30 fps (C's 0.05 ms tolerance).
- `[clip]` clip missing, empty, unreadable duration, or <20.0s.
- `[timestamps]` unparseable/missing times (including a missing build time),
  out-of-window, or build/play/smoke out of order.
- `[git]` verify-meta `git_head` differs from build/provenance source revision.
- `[exit-codes]` any non-zero pipeline/checker phase.
- `[game-spec]` game spec differs from root spec.
- `[synthetic]` any evidence JSON marked `"synthetic": true` without
  `--allow-synthetic`.
- `[aggregate]` aggregate write failure.

`check_evidence` writes `$GAME/evidence/evidence.json` on success (and a
FAIL aggregate on failure) with status, artifact hash/size, p95 median,
captures, AC trace, timestamps and errors. The aggregate's capture block is
derived from the checks: `native=true` / `resolution=1920x1080` only when all
six PNGs and the standalone-player binding pass; otherwise `native=false` and
`resolution=null`. It hashes every file it trusts.

## Self-test (no Unity)

```bash
python3 artifacts/phase2.2/checkers/run_selftest.py
```

Result: **47/47 cases pass**. Outputs are in
`artifacts/phase2.2/checkers/outputs/` (`SUMMARY.txt` plus one file per case
with the exact command, output, exit code, expected gate and `RESULT`).

Highlights:

- `check_trace-2.1-xml-fail`: the tracked 2.1 `artifacts/phase2/playmode.xml`
  fails on AC2-AC7 (`[ac-pass]`), proving the real empty scaffold is red.
- `check_trace-edited-copy-fail`: appending one comment to the game copy fails
  `[hashes]` against the scaffold manifest.
- `check_trace-zero-tests-fail`: zero-case XML fails `[zero-tests]`.
- `check_trace-spec-semantics-fail`: an AC7 meaning edit fails `[spec]`.
- `check_spec-missing-target-platform-fail` fails `[target_platform]`;
  `check_spec-root-game-mismatch-fail` fails `[game-spec]`;
  `check_spec-pilot0-skip` documents the explicit historical exemption.
- `check_quality-missing-ac-fail` fails `[acceptance]`; anchor-count edit fails
  `[dimensions]`.
- `check_evidence-synthetic-pass`, synthetic-aggregate marker, absolute-path,
  no-verify-meta, stale-verify-meta, stale-verify-meta-git, 20 s clip and
  30 fps 33.3-declared (p95 33.31) variants pass; the failure matrix rejects
  zero samples, short play, empty/stale nonce, editor=true, 1280x720 probes,
  upscaled captures, duplicate capture hashes, empty live evidence, omitted
  smoke meta fields, sustained fps below 90%, p95 median 21 ms / 33.40 ms at
  30 fps, build exit 1, empty build log, missing build time, unbound play
  probe, git revision mismatch, stale timestamps, 10 s clip, edited artifact
  hash, edited AC manifest, edited game spec, a missing `--allow-synthetic`
  flag and symlinked evidence JSON.

The synthetic fixture is generated by `synthetic/build_fixture.py` under
`/tmp/opencode/phase2.2-checkers-synthetic/game/` (the self-test rebuilds it in
its own temp directory). No generated game, `Builds`, `Library`, `Logs` or
`__pycache__` tree is committed. It carries `"synthetic": true`, solid-color
PNGs, a header-only 21 s `mvhd`, and an ELF-magic text placeholder artifact in
`/tmp` only. **Never copy it into a real game as acceptance evidence.**

## Reproduce the 2.1 failure path by hand

```bash
make new SLUG=fixture                    # or bash scripts/new_game.sh fixture
python3 scripts/check_trace.py --game games/fixture --spec specs/fixture.json \
  --xml artifacts/phase2/playmode.xml --scaffold scaffold   # exit 1, AC2-AC7
chmod +w games/fixture/Assets/Tests/PlayMode/AcceptanceTests.cs
printf '\n// edited\n' >> games/fixture/Assets/Tests/PlayMode/AcceptanceTests.cs
python3 scripts/check_trace.py --game games/fixture --spec specs/fixture.json \
  --xml games/fixture/evidence/tests/playmode.xml --scaffold scaffold  # exit 1, hashes
```

Clean up `games/`, `scaffold/Library`, `scaffold/Logs`, `Builds/` and temp dirs
before committing. No push.

## Risks / integration notes

- Cooperative fabrication is out of scope: the checker binds hashes, nonces,
  probe/meta IDs and timestamps, but cannot prove pixels were not synthesised.
  Native 1920x1080 is enforced from PNG IHDR + player probe metadata.
- The clip gate is strict 20.0 s. B must record 20+ s with margin; B's internal
  19.5 s tolerance is not the acceptance gate. A 20.0 s clip is covered by
  `check_evidence-clip-20s-pass`.
- `smoke/runN.meta.json` is required by `check_evidence` for nonce/probe/input
  binding; C writes it. If C changes names, that is an integration blocker.
- 30 fps actual gate is 33.35 ms. A declared `thresholds.max_p95_ms` within
  0.05 ms is accepted for rounding, so C's current 33.3 declaration passes while
  the p95 median itself must still stay <=33.35. 60 fps stays at 16.7 ms.
- `check_spec` accepts E's string `target_platform`/`acceptance_environment`
  fixtures; the stale object-shape fixture is not the contract. It requires
  non-empty title/fantasy/core_verb/goal/hazard/win/lose/restart/art/audio/
  done_when, three screens and controls.start.
- Every checker sets `sys.dont_write_bytecode = True` before local imports, so
  running the gate does not create `scripts/__pycache__` for `check_scope` to
  flag.
- Verify-meta fallbacks keep A's current "write meta at finalize" order working: a
  missing file derives the window/status from stage evidence, and a meta whose
  `finished_at_utc` predates the stage files is ignored with a NOTE. A stale
  meta's old git revision is also ignored (`[git] stale verify-meta git_head
  ignored`); the [git] mismatch gate applies only to a current meta. When the
  file is current it is authoritative.
- A symlinked evidence JSON is rejected with `[synthetic]` under normal
  acceptance mode, so the synthetic gate cannot be bypassed with a symlink.
- `--allow-synthetic` aggregates carry `"synthetic": true`; the committed
  `check_evidence-synthetic-pass.evidence.json` is such a self-test aggregate.
- `quality.json` anchors are labels for scores 0,1,2,3,4; critic scoring and
  agreement are Phase 5, not enforced here.
- No Unity process was started by this slice. Rollback: delete the three
  schemas, the template, the four checkers, the fixture spec additions and this
  `artifacts/phase2.2/checkers/` directory.
