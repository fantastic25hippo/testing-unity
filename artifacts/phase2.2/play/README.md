# Phase 2.2 — Agent B: native play / capture evidence

Scope: `scripts/play.sh`, `scripts/play_verify.sh`, and the X11 helpers
`window_ctl.py`, `capture_report.py`, `x11_input.py`, `play_wait.py`.

Branch: `t3/phase2-play-native-capture`
Base commit: `eaa86ef` (the rolled-back `/tmp/opencode/phase2-*` tree was not used)
Worktree: `/home/sahil/.t3/worktrees/testing-unity/t3-2acc12d3-2325a154bb68ed54`
Game under test: `games/fixture` (`make new SLUG=fixture`, 71 tracked files, no gameplay)
Player: A's ACTUAL canonical StandaloneLinux64 tree, build source revision `ae87482`
(code tip `38c585a`), from
`/tmp/opencode/phase2.2-core-player-38c585a-actual/fixture`, copied into
`games/fixture/Builds/` for this run:
- executable SHA-256 `acca1b8568202670d3dba8f06c2fc82be8e7d33b9674655ab3d6fbb4dd0eae59`
- tree SHA-256 `63f5f7ce52ec0457e7c6a6e7a0952692019095aed0da147663929af8420455ef`
- 183 files; boot.config GUID `f5ef2da0e4664511ada6a0285f0ffb44`
- tree method `find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum`
- declared and observed executable/tree values matched (`B_ARTIFACT` gate passed)

The earlier declared `82a878ad…`, intermediate `924f4e50…` and retired `46221316…`
aggregate tree values are **stale/retired**; none is used for this binding. No new
build was made here. This evidence was regenerated against the actual `ae87482`
artifact after C's smoke released `:0`.

## What was proven

1. **Live Editor gate passed** (`scripts/play.sh games/fixture`):
   - no stale Editor was present this run; the stale-close path was exercised in the
     prior run and remains in the script;
   - `unity open --until-ready` opened a real GUI Editor;
   - not batch (`batch_mode:false`, `editor:true`);
   - `Assets/Scenes/Main.unity` opened explicitly (a fresh game opens an untitled
     scene — the S5 symptom) and the selfcheck reported exactly one GameRoot,
     RunProbe, camera and Light2D;
   - Input System only (`handler:1`, package `1.20.1`), Main enabled in the
     StandaloneLinux64 build list;
   - `unity recompile --strict`: up to date, 0 errors, 0 warnings;
   - cursor-based `console status` / `console get`: 0 errors, 0 warnings,
     `compilationFailed:false`, no dropped entries;
   - `editor.playmode start`, then a `script eval` of
     `EditorApplication.isPlaying` confirmed through `console get` (the S2
     ambiguity: eval prints no stdout), then `editor.playmode stop`;
   - Editor closed, 0 instances afterwards.

2. **Native standalone capture path works** (`scripts/play_verify.sh games/fixture`):
   - launch at `-screen-fullscreen 0 -screen-width 1920 -screen-height 1080 -popupwindow`;
   - X11 client located by pid/title, geometry exactly `1920x1080` at `+0+0`;
   - pointer parked, widget focused, RunProbe reported
     `editor:false`, `resolution:1920x1080`, `mode:Windowed`, nonce matched;
   - one native `title.png` captured with XGetImage from the player client drawable
     (not the Editor Game view), exactly 1920x1080, SHA-256 recorded;
   - 20.000 s / 600-frame / 1920x1080 H.264 clip captured with
     `ffmpeg -f x11grab -window_id`.

3. **Empty scaffold correctly fails named S3**:
   - `Space` was sent through XTEST with input focus on the player client
     (`focus == player window`), RunProbe stayed `Title`, `play_entries=0`,
     `run_serial=0`;
   - `play_verify.sh` waited 8 s for `Playing`, then failed with
     `S3: state Playing ... not reached ... refusing to fabricate the play capture`;
   - no `play`, `win`, `restart_play`, `lose`, `restart` PNGs were invented;
   - `captures.json` lists the five missing states and sets `passed:false`;
   - the 20 s clip is title-only failure evidence, not acceptance gameplay.

This is the intended empty-scaffold state. Full six-state success requires Phase 3
gameplay; it is not claimed here.

## Critic batch 2.2-BR-B-R2 (F1–F12) — code applied, canonical evidence regenerated

All B-owned findings are applied in the code on this tip and the evidence was
regenerated against A's actual `ae87482` build (code tip `38c585a`). The JSON evidence in this
directory now carries the real player pid, resolved launch args, final declared
and observed artifact hashes, pointer policy, scene-open output, and clean
live/postcondition records. `player-meta.json` `pid` matches `window.json.pid`;
`scene-open.txt` is retained in `logs/live/`.

**Artifact identity binding:** `play_verify.sh` computes the observed executable
and tree with A's `build.sh` method
(`find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum`), records
declared/observed/method/file count/match flags/note in `player-meta.json` and
`play.json`, and fails `B_ARTIFACT` if either declared value differs. The final
declared executable/tree (`acca1b85…` / `63f5f7ce…`) matched the copied tree.
The earlier `82a878ad…`, `924f4e50…` and retired `46221316…` aggregate values are stale/retired and not used.

- **F1** `player-meta.json` is now written after `PLAYER_PID=$!`, carries the
  real player pid, and `play_verify.sh` asserts `window.json.pid == PLAYER_PID`
  before using the window (mismatch → `S12`).
- **F2** `play.sh` re-parses `live.json.passed` in `on_exit` and forces
  `B_LIVE`/exit 3 if a zero exit still says `passed:false`; explicit
  selfcheck/recompile/final-console postconditions are checked before handoff.
- **F3** `play_verify.sh` checks final probe mode (not fullscreen), `play_entries`
  and `run_serial` (3/3 → otherwise `S13`), and refuses exit 0 unless
  `play.json.passed:true`.
- **F4** the final console read uses the first cursor, not the final-status cursor;
  final `groundTruth.consoleErrors`, `compilationFailed`, `reset` and `dropped`
  are checked.
- **F5** `window_ctl.py` with `--pid` requires pid equality and ignores
  title/class; there is no OR fallback. `play_verify.sh` also asserts the window
  pid equals the launched pid.
- **F6** clip contract is now 20.0 s (not 19.5), with a frame-rate gate:
  `frames >= duration*30` or `avg_frame_rate >= 30/1`.
- **F7** Unity status parsing accepts only `success:true` or
  `STATUS_NO_INSTANCES` as zero instances; malformed/failed status returns
  sentinel `-1` and fails `B_EDITOR_BUSY`/close instead of guessing zero.
- **F8** README no longer claims a stale Editor was closed in this run; the
  stale-close path was exercised in the prior run and remains covered by code.
- **F9** the script records scene-open stdout and exit in `open.log` and
  retains `scene-open.txt`; this run includes `logs/live/scene-open.txt`.
- **F10** pointer parking is checked (no `|| true`), records the policy and
  requested/actual point, and fails `S12` on mismatch. On this single 1920x1080
  screen the declared policy is `inside-client-top-right` (away from the usual
  restart control); the script prefers left/above/right/below-of-client when
  the display has room.
- **F11** live-gate failures now carry a `stall` field where mapped:
  `S2` for console/play-mode probe, `S4` for selfcheck/input, `S5` for scene
  open, `S9` for strict recompile. `failure.json` and `live.json` both carry it.
- **F12** launch args now record the resolved probe/log paths, not
  `<evidence>` placeholders.
- **Residual** `capture_report.py` requires `image.format == "PNG"`; a JPEG
  renamed to `.png` is rejected. Six-state real success still requires Phase 3.
- **Shape note for E/D:** `live.json.editor` is an object
  (`{gui,batch_mode,pid,...}`), not a bool. `E`'s fault fixture may expect a
  bool; `D` accepts the object. Do not change E; the post-merge fixture should
  adapt (e.g. use `editor.gui` or accept the object).

### Round 3 (R3-F1–F5)

- **R3-F1** raw text logs are trailing-whitespace-normalized before hashing in
  this evidence directory; binary PNG/MP4 bytes are unchanged. `git diff --check`
  is 0.
- **R3-F2** `B_ARTIFACT` exits 10 and `B_PLAY_JSON` exits 11, distinct from
  `4=S11/no-player` and `5=S3`.
- **R3-F3** `B_SELFCHECK` now parses the human selfcheck payload and selects a
  stall: `input.ok:false → S4`, `scene.ok:false → S5`,
  `build.ok:false → S11`, `unity-version`/packages/unknown → `S1`; the
  failure carries `stall_detail`.
- **R3-F4** `consoleWarnings == 0` is a live postcondition and is included in
  `live.json.passed`.
- **R3-F5** `source_revision:ae87482` and
  `artifact_identity:"ARTIFACT_IDENTITY.json"` are recorded in
  `player-meta.json`, `play.json` and `ARTIFACT_IDENTITY.json`.

## Exit codes observed

| Command | Exit | Meaning |
|---|---|---|
| `bash scripts/play.sh games/fixture` | 5 | live gate passed; player capture failed named S3 on the empty scaffold |
| `bash scripts/play_verify.sh games/fixture` (standalone, after build copy) | 5 | native title capture + clip valid; Play unreachable → S3 |
| `python3 scripts/capture_report.py manifest ...` (synthetic checker self-test) | 0 | six distinct 1920x1080 PNGs + 20 s clip pass |
| same synthetic manifest with a duplicated PNG | 1 | duplicate hash rejected |
| `python3 scripts/play_wait.py` (synthetic Playing doc) | 0 | state matched |
| `python3 scripts/play_wait.py` (synthetic Title doc asking for Playing) | 3 | timeout reported with last state |

The synthetic self-tests are checker exercises only; they were run in
`/tmp/opencode/b-selftest`, never in `games/fixture`.

`play_verify.sh` exit codes: `0` pass, `2` usage, `4` S11/no player, `5` S3,
`6` S6/XTEST, `7` S10/S12, `8` player/probe, `9` editor busy,
`10` `B_ARTIFACT` identity mismatch, `11` `B_PLAY_JSON` derived pass failure.

## Synthetic success-path self-test (not acceptance evidence)

The empty scaffold can only exercise the S3 failure path, so the six-state
success mechanics were exercised separately with a clearly synthetic X11 player
in `/tmp/opencode/b-selftest-game` (not in this repo, not `games/fixture`, not
`make verify` evidence):

- fake window `selftest`, 1920x1080, RunProbe-shaped JSON, real XTEST key handling;
- `bash scripts/play_verify.sh /tmp/opencode/b-selftest-game` → exit 0;
- six distinct native 1920x1080 PNGs (title/play/win/restart_play/lose/restart)
  captured after probe-state waits, no duplicate hashes;
- 20.0 s / 600-frame / 1920x1080 clip;
- probe `editor:false`, `final:true`, nonce bound, `play_entries=3`,
  `run_serial=3`;
- the initial window was 1920x1008 and the script resized it to 1920x1080,
  exercising the resize path.

The fake states change color by state/run serial, so this proves the capture and
state machinery, not any real gameplay. It is deliberately not copied into this
evidence directory.

## Evidence layout

Copied from `games/fixture/evidence/play/` (the game tree is ignored and removed
before the commit):

- `ARTIFACT_IDENTITY.json` — actual `ae87482` executable/tree/file-count binding,
  declared-vs-observed match, and the stale aggregate values explicitly not used;
- `live.json` — live Editor gate summary (`passed:true`, `play_verify_exit:5`);
- `play.json` — standalone run summary (`passed:false`, failure S3, probe binding,
  canonical artifact SHA-256/tree SHA-256/file count);
- `captures.json` — native capture manifest (title present/valid; five missing);
- `runprobe.json` — final RunProbe document (`final:true`, `editor:false`,
  nonce shown, 1920x1080 Windowed, zero play entries);
- `captures/title.png` — native 1920x1080 title frame (flat blue: the empty
  scaffold has no UI/art);
- `clip.mp4` — 20.000 s, 600 frames, 1920x1080 H.264 title-only failure clip;
- `selftest/RESULTS.md` — static/synthetic tests for this critic batch; explicitly
  not acceptance evidence;
- `logs/` — live-gate JSON/logs, redacted player log, stdout, clip log, input event,
  focus/pointer/geometry, and the S3 wait error. `scene-open.txt` is retained when
  the scene-open path runs; its exit is also in `open.log`.

Absolute paths inside the JSON point at the original ignored game tree.
Binary PNG/MP4 copies are byte-for-byte. Raw text logs are copied with
trailing-whitespace normalization (strip only end-of-line spaces/tabs) before
hashing; JSON is copied verbatim. `MANIFEST.sha256` binds this directory in that
normalized form.

Validate:

```bash
cd artifacts/phase2.2/play
sha256sum -c MANIFEST.sha256
file captures/title.png                 # 1920x1080
ffprobe -v error -show_entries stream=width,height,nb_frames \
  -show_entries format=duration -of json clip.mp4
grep -RniE 'accessToken|hubSessionId' . || true
```

## Honest limits

- No gameplay, no Phase 3, no scene/player/cells/hazards/UI/win-lose changes.
- No Editor Game-view capture: the live gate only starts/stops Play mode.
- Success path (play/win/restart_play/lose/restart) cannot be exercised on the
  empty scaffold; it fails named S3 rather than faking states.
- The title frame is legitimately uniform; `uniform:true` is recorded, not hidden.
- The S3 rectification is Phase 3 gameplay, outside this phase.
- No token, no push, no PR, no mirror/bundle.
