# Phase 2.2 — Agent C: 60-second player smoke (gate S8)

Status: **scripts complete and exercised against A's real player** on the empty 2.1
scaffold: three full runs, native 1920×1080, zero play frames, S8 failure as required.
Real evidence is under `real-run/`; first-pass synthetic evidence is under this directory.
Branch `t3/smoke-60s-player-probe-runs`, base `eaa86ef`. No Unity Editor or player was used
for the first-pass unit tests; the real runs used the A-built player only. No push.

## Owned files

| File | Purpose |
|---|---|
| `scripts/smoke_player.sh` | Gate driver: three full 60 s standalone-player runs, fresh nonce, Space via XTEST, then stats |
| `scripts/smoke_stats.py` | Validates the three RunProbe JSONs, computes p95 median-of-3, writes `smoke.json` |
| `scripts/smoke_window.py` | Self-contained X11 helper: find/info/park/focus/XTEST Space/WM_DELETE close (does not use B's `window_ctl.py`) |
| `scripts/smoke_launch.py` | Launch/wait/close one player run, records `runN.meta.json` |
| `artifacts/phase2.2/smoke/**` | This README, synthetic self-tests, first-pass log; no top-level REPORT/MANIFEST (orchestrator-owned) |

Interfaces match the phase brief:

```bash
scripts/smoke_player.sh "$GAME"
python3 scripts/smoke_stats.py --game "$GAME" [--spec "$SPEC"]   # used by smoke_player.sh
scripts/smoke_launch.py run ...                                  # used by smoke_player.sh
scripts/smoke_window.py status|find|info|park|focus|send-space|close
```

## What the gate enforces (`smoke_stats.py`, gate `S8`)

Three sequential runs of the standalone player at **native 1920×1080**, each launched with
`-probe-out $GAME/evidence/smoke/runN.json`, a fresh `-probe-nonce`, and **no
`-probe-autostart`**. Per run, checked from the probe + launcher metadata:

- total `frames` and `play_frames` ≥ **3600** at target_fps 60 (≥ **1800** at 30);
- `play_seconds` ≥ **60.0** and sustained fps ≥ 90 % of the declared target;
- `samples > 0`, `samples_dropped` key present and exactly 0, and `samples ≥ play_frames - 2`;
- `p95_ms > 0`; aggregate **p95 median-of-3 ≤ 16.7 ms** at 60 (**exact**) and ≤ 33.3 ms
  at 30. The 30 fps case records a **measurement-rounding exception, not a threshold
  change**: the comparison limit is 33.35 ms because 1/30 = 33.333 ms while the plan
  displays 33.3; C and D align at 33.35. At 60 fps there is no tolerance: 16.72 ms fails;
- exactly one Play entry: `play_entries == 1`, exactly one `to=Playing` transition,
  `run_serial == 1` (catches S13's stray restart); the transition must carry a present,
  non-negative `seconds` value;
- non-empty nonce, unique across runs, matching launcher metadata, carrying a fresh
  `smoke-YYYYMMDDTHHMMSSZ-rN-<hex>` timestamp. The nonce may precede the script start by
  at most 2 s (clock granularity); older nonces are stale;
- `final == true`, `editor` is exactly `false`, `batch_mode` is exactly `false`
  (missing safety flags fail);
- resolution exactly 1920×1080;
- `input_method == "xtest-space"`, `focus_ok == true`, `input_sent == true`;
- launcher metadata `ok == true`, `errors == []`, `exit_code == 0`, and pointer exactly
  `{"x":4,"y":4}`; any launcher/player failure is fatal;
- Play transition follows the recorded Space timestamp by ≤ 10 s — a transition before
  the input (or an `-probe-autostart` argv) is rejected as autostart;
- probe SHA-256 is present and equals the launcher metadata (binds the sampled file).

Named rejections include **zero play frames / short play (<60 s) / zero samples / empty
nonce / stale nonce / autostart / wrong pointer / launcher failure / missing safety flag /
non-native resolution / Editor probe / non-final probe / restart / missing transition
seconds / p95 median too high** — every failure line starts with `S8`.

### Empty scaffold behaviour

On the 2.1 scaffold `GameRoot.Update` is empty, so Space cannot start a run. The driver
still launches and runs **all three full durations**, parks the pointer, focuses the
window, and sends Space. The probe then has zero play frames/samples; stats fails with:

```text
S8: empty scaffold: zero play frames in all 3 runs (Space did not start the run; no fake start)
```

Nothing is skipped, short-circuited, or fabricated. The run logs and probes remain the
honest evidence of the failed gate.

## Launch procedure (when a player is available)

1. Ensure **no other player with the same artifact basename or Unity Editor is running**
   (B must not be in `play_verify`; one Editor at a time). `smoke_player.sh` refuses those
   before every run.
2. Copy A's `Builds` tree into `$GAME/Builds/` (recommended) or repo-root `Builds/`.
   Resolution precedence: `--artifact` > `spec.artifact` > `$GAME/Builds/<slug>.x86_64`
   > `$REPO_ROOT/Builds/<slug>.x86_64`.
3. `make new SLUG=fixture` (or `bash scripts/new_game.sh fixture`); `games/` stays ignored.
4. `scripts/smoke_player.sh games/fixture` — no flags needed for A's game-local layout.
5. Evidence lands in `games/fixture/evidence/smoke/`; generated `games/`, `Builds/`,
   `Library/`, and logs are removed before committing (only this artifact subdirectory is
   force-added; `artifacts/` is git-ignored).

Each run uses:

```text
<artifact> -probe-out games/<slug>/evidence/smoke/runN.json
           -probe-run-id smoke-rN-<stamp>-<hex> -probe-nonce smoke-<stamp>-rN-<hex>
           -screen-fullscreen 1 -screen-width 1920 -screen-height 1080 -logFile runN.log
```

`RUN_PROBE_OUT`, `RUN_PROBE_RUN_ID`, `RUN_PROBE_NONCE`, and `RUN_PROBE_AUTOSTART` are
removed from the child environment. The pointer parks at (4,4), EWMH activation + input
focus is verified, XTEST sends Space press/release, the full play window is waited out,
then `WM_DELETE_WINDOW` closes the player; SIGTERM/SIGKILL are fallbacks. Timestamps,
window id/geometry, pointer position, focus result, full argv, exit code, and probe
SHA-256 are recorded in `runN.meta.json`.

## Real run on the empty scaffold (round-6 rebind, 2026-12-10)

A's actual canonical player tree was verified before use:

```text
source revision ae87482, code tip 38c585a
preserved at /tmp/opencode/phase2.2-core-player-38c585a-actual/fixture
executable fixture.x86_64 sha256 acca1b8568202670d3dba8f06c2fc82be8e7d33b9674655ab3d6fbb4dd0eae59
183 files, tree sha256 63f5f7ce52ec0457e7c6a6e7a0952692019095aed0da147663929af8420455ef
boot.config build-guid f5ef2da0e4664511ada6a0285f0ffb44
```

It was copied to `games/fixture/Builds/`; the **exact required one-argument invocation**
resolved it through the game-local fallback:

```bash
bash scripts/smoke_player.sh games/fixture
# resolved artifact: games/fixture/Builds/fixture.x86_64
```

Result (round-6 rebind): **exit 1, S8 FAIL, zero play frames in all three runs** — the correct
empty-scaffold outcome. Frames were **4089 / 3787 / 3786** (all ≥3600), all three at native
1920×1080, final state `Title`, `play_entries=0`, unique fresh nonces, `editor=false`,
`batch_mode=false`, `samples_dropped=0`, `input_sent=true`, `focus_ok=true`,
`probe_ready_before_input=true`, `final=true`, pointer exactly `{4,4}`, `meta.ok=true`,
`meta.errors=[]`, `exit_code=0`, and `probe_sha256` present/equal. Runs 2–3 closed via
WM_DELETE in 63.8 s; run 1 required one WM_DELETE resend and closed at 68.8 s with a final
probe (longer, not shorter). **Launcher failures: 0/3.** Nothing was skipped or fabricated.
Per-run raw evidence: `run{1,2,3}.json`, `run{1,2,3}.meta.json`, `run{1,2,3}.log`; aggregate
`smoke.json`; `display.json`; `console.log`; `summary.json`; `build-verification.txt`;
`paths.json`; `MANIFEST.sha256`; `archive-game/`.

Build provenance: executable sha256 and canonical tree **both match exactly** — executable
`acca1b85…`, tree `63f5f7ce…` (183 files), boot GUID `f5ef2da0…`, declared and observed in
`build-verification.txt`. Retired trees are labelled explicitly (and were not used):

```text
canonical_tree_sha256=63f5f7ce52ec0457e7c6a6e7a0952692019095aed0da147663929af8420455ef
older_tree_sha256=4622131674ea91fc6acccbdf8624a37856cdb90f9ef28784fff47be2beb01d83 (superseded; prior round-4 canonical, not used)
older_tree_sha256=924f4e50be88e9d2548bf1baa2b7d9afede0fe3afab4e0668e63b20f5e66bfca (superseded; interim tree, not used)
older_tree_sha256=82a878ad996ca2b4699791ea50d0dd69406d7cb97c78a0cf126073b27cd2196b (stale; initial declared tree, not used)
```

Notes for the critique round:

- **Earlier discarded attempt (pre-fix):** an interactive Unity Editor window with a foreign
  PID matched the product title before the player window appeared. The PID-safety check
  refused input and the attempt was deleted. The window finder now accepts only the launched
  PID (or a PID-less window) when a PID is supplied, and a pre-run guard refuses another
  player with the same artifact basename or any `/Editor/Unity`. This R2 run had no conflict.
- **Close handling:** WM_DELETE with one retry at 5 s and a 20 s limit; all three R2 runs
  closed cleanly (no escalation, no resend).
- **Artifact layout:** the one-argument command now works with A's game-local build;
  precedence is `--artifact` > `spec.artifact` > `$GAME/Builds/<slug>.x86_64` >
  `$REPO_ROOT/Builds/<slug>.x86_64`.

### Self-contained archived evidence

`real-run/archive-game/` is a runnable archived copy: `spec.json` + `evidence/smoke/`
probes/metas/logs/smoke. Its evidence-file paths and `probe_sha256` values are rewritten to
the archive so nothing depends on deleted `games/` staging. Verified with:

```bash
python3 scripts/smoke_stats.py --game artifacts/phase2.2/smoke/real-run/archive-game \
  --out /tmp/opencode/c-archive-smoke-check.json   # exit 1, same S8 zero-play failure
```

`real-run/paths.json` maps the historical staging paths to the archive, and
`real-run/MANIFEST.sha256` hashes every archived file (raw and archive-game). Raw probes stay
byte-identical (probe hashes bind them); only `.log`/`console` trailing whitespace was stripped.
The top-level `artifacts/phase2.2/MANIFEST.sha256` remains orchestrator-owned and untouched.

## Evidence written under `$GAME/evidence/smoke/`

```text
run1.json run2.json run3.json          RunProbe final documents
run1.meta.json run2.meta.json run3.meta.json   launch/input/close metadata
run1.log run2.log run3.log             player logs (auth flags redacted if present)
display.json                           native display preflight
smoke.json                             aggregate gate document
```

`smoke.json` schema (for D's `check_evidence.py`): `kind="smoke_player"`, `gate="S8"`,
`status`/`ok`, `target_fps`, `resolution_required`, `thresholds`, `artifacts`,
`zero_play_frames`, `p95_values_ms`, `p95_median_ms`, `p95_cv_percent`, `failures`,
`warnings`, and `runs[]` with nonce/frames/play_frames/play_seconds/samples/p95/
play_entries/resolution/editor/batch_mode/samples_dropped/final/input timestamps, plus
`pointer`, `meta_ok`, `meta_errors`, and `exit_code` copied from `runN.meta.json`, and
per-run `ok`/`errors`. `p95_cv_percent` is recorded; median-of-3 is always the gate
statistic (all runs kept).

## First-pass proof (synthetic, no player)

`artifacts/phase2.2/smoke/firstpass.log` contains exact commands and exit codes:

- `bash -n scripts/smoke_player.sh` → 0; AST parse of all three Python scripts → 0.
- `smoke_window.py status` on `:0` → 1920×1080, XTEST present.
- Read-only window `find`/`info` and **dry-run** park/focus/send-space/close → 0; no
  pointer warp, key event, focus change, or window close was performed.
- `smoke_launch.py run --dry-run` → argv contains no `-probe-autostart`; meta
  `autostart=false`.
- `smoke_player.sh --help` → 0; `--dry-run` → 0 (prints three planned launches, states it
  is not acceptance evidence); missing artifact → exit 3 with **no run attempted**.
- `selftest/run_selftest.py` → **27/27**: valid 60 fps, valid 30 fps, 30 fps
  vsync-period (33.31 ms median), median-of-3 pass, short play (31 s), short play at
  59.1 s, zero play (empty scaffold), zero samples, empty nonce, stale nonce
  (script start −240 s), autostart flag, transition before input, transition seconds
  negative, transition seconds missing, Editor probe, Editor flag absent, batch flag
  absent, samples_dropped absent, probe_sha256 absent, wrong pointer (100,100),
  launcher `ok=false`/`exit_code=1`, 1600×900, non-final, p95 16.72 ms, p95 median fail,
  nonce mismatch, missing run.

All fixtures are generated in `/tmp/opencode` by `selftest/run_selftest.py` and are
clearly labelled `SYNTHETIC checker selftest; NOT acceptance evidence`. They exercise
only the checker logic; they cannot satisfy `make verify` and were not copied into a game.

**Hash reproducibility:** `firstpass.log` records `code_fix_tip`, `evidence_tip`, the exact
`scripts_tree_hash_command` (`git ls-tree -r <tip> -- scripts | sha256sum`) and its actual
output, plus the evidence-tree hash command/output. No custom canonicalization is used.
The final log-only commit cannot contain its own SHA; the log names the real code/evidence
tip and the scripts hash remains valid at the final tip because the scripts are unchanged.
The round-4 real-run rebind supersedes the archived real-run evidence in a later commit;
the synthetic firstpass log remains an accurate historical proof for the tested scripts.

## Constraints / risks

- Needs an X display ≥ 1920×1080 with XTEST (verified `:0`, 1920×1080, XTEST true).
  Unity fullscreen is used so the player's reported resolution is native 1920×1080.
- Must not run concurrently with B's player or a Unity Editor; the script scans
  `/proc/<pid>/exe` and refuses another process with the **same artifact basename** (covers
  B's worktree copy) or any `/Editor/Unity` process before every run. Window lookup also
  refuses a foreign PID when a player PID is known. Close is WM_DELETE with one retry and a
  20 s limit; the R2 runs closed cleanly.
- A owns `Makefile`/`scripts/verify.sh`; add `smoke_player: scripts/smoke_player.sh "$(GAME)"`
  (or equivalent) there. C does not edit those files.
- D's `check_evidence.py` should treat `smoke.json` as the S8 aggregate and re-read
  `runN.json`/`runN.meta.json` for nonce/frame/p95 binding; schema is documented above.
- If the player takes focus/fullscreen differently on a machine, `smoke_window.py` exposes
  `find`, `info`, `park`, `focus`, and `send-space` independently for diagnosis.
- No gameplay, no Phase 3, no scaffold/test/spec edits, no push.

**Real run executed**: empty scaffold fails S8 with zero play frames in all three full runs;
evidence is committed under `real-run/`.
