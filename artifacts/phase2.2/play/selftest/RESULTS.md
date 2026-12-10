# B-owned static/synthetic self-tests (not acceptance evidence)

These were run for critic batch `2.2-BR-B-R2` without launching a Unity Editor or
player. No real game state is claimed here.

| Test | Command | Exit | Expected |
|---|---|---:|---|
| syntax | `bash -n scripts/play.sh; bash -n scripts/play_verify.sh` | 0 | parse OK |
| Python syntax | `python3 -m py_compile scripts/*.py` | 0 | import/parse OK |
| six synthetic PNGs + 20 s / 30 fps clip | `capture_report.py manifest ...` | 0 | pass |
| 19.5 s clip vs 20.0 s contract | `capture_report.py clip --min-duration` (default 20.0) | 1 | rejected: `duration 19.50s < 20.00s` |
| 20 s clip at 10 fps (200 frames) | `capture_report.py clip` | 1 | rejected: frame-rate gate |
| JPEG renamed to `.png` | `capture_report.py png` | 1 | rejected: `format 'JPEG' is not PNG` |
| duplicate PNG in manifest | `capture_report.py manifest` | 1 | duplicate hash rejected |
| windowed probe mode | `play_wait.py --expect-windowed` | 0 | match |
| fullscreen probe mode | `play_wait.py --expect-windowed` | 3 | rejected |
| pid-only window match | `window_ctl._matches` unit check | n/a | pid match true; pid mismatch false even with decoy title/class; no-pid title/class still match |
| status empty | status parser function | 0 instances | `success:false` + `STATUS_NO_INSTANCES` |
| status foreign error | status parser function | `-1` sentinel | not zero |
| status open | status parser function | 1 instance | `success:true` |
| status malformed | status parser function | `-1` sentinel | not zero |
| tree-hash method stability | synthetic 3-file tree, A `build.sh` method | n/a | same tree → same hash; one byte changed → different hash |
| selfcheck stall mapping | synthetic human selfcheck payloads | n/a | input→S4, scene→S5, build→S11, packages/unity→S1 |
| console warnings gate | exact `play.sh` postcheck on final live JSON, warning forced to 1 | 2 | rejected with `consoleWarnings=1` |
| clean postcheck | exact `play.sh` postcheck on final live JSON | 0 | pass |

The six synthetic PNGs and clip were generated in `/tmp/opencode/b-critic-selftest`;
they are not the committed `captures/`. The committed `play.json`/`player-meta.json`
are now the actual `ae87482` canonical run (code tip `38c585a`) with the F1–F12 fixes: declared and
observed executable/tree matched, player pid matched the X11 window pid, launch
args are resolved, and the pointer policy is recorded. The final run passed
`PLAY_ARTIFACT_SHA_DECLARED` / `PLAY_ARTIFACT_TREE_DECLARED`; a mismatch fails
`B_ARTIFACT` (exit 10) before launch. `B_PLAY_JSON` uses exit 11. Raw text logs in
this evidence directory are trailing-whitespace-normalized before hashing.
