#!/usr/bin/env bash
# Gate S8: three full 60 s standalone-player runs at native 1920x1080.
#
# Each run:
#   1. launches Builds/<slug>.x86_64 (or spec.artifact) with a fresh nonce,
#      -probe-out $GAME/evidence/smoke/runN.json, and NO -probe-autostart;
#   2. parks the pointer away from the game UI, focuses the player window,
#      and sends Space through XTEST (real input, not probe autostart);
#   3. waits the full 60 s play window, closes the window, and records
#      runN.meta.json with launch/input/close timestamps and the probe hash.
# Then smoke_stats.py validates frames, play entries, samples, nonce,
# native resolution, input-driven start, and p95 median-of-3, and writes
# smoke.json. It exits 0 only if every S8 threshold passes.
#
# On the empty 2.1 scaffold Space cannot start a run: all three full durations
# are still executed, and the gate fails as S8 with zero play frames.
#
# Usage: scripts/smoke_player.sh "$GAME" [--dry-run]
# Env:   SPEC=<spec.json> overrides $GAME/spec.json
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GAME_IN=""
DRY_RUN=0
PLAY_SECONDS=60
WARMUP_SECONDS=2
GRACE_SECONDS=3
ARTIFACT_OVERRIDE=""

usage() {
  local code="${1:-2}"
  cat >&2 <<'EOF'
usage: scripts/smoke_player.sh "$GAME" [--dry-run]
       [--play-seconds N] [--warmup-seconds N] [--artifact PATH]

$GAME is games/<slug> with a spec.json. The acceptance thresholds themselves
are fixed by smoke_stats.py (>=3600 frames at 60 fps, >=1800 at 30; p95
median-of-3 <=16.7/33.3 ms; exactly one state=Play; fresh nonce; native
1920x1080). --dry-run prints the three planned launches without running Unity.
EOF
  exit "$code"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --play-seconds) PLAY_SECONDS="${2:-}"; shift 2 2>/dev/null || usage ;;
    --warmup-seconds) WARMUP_SECONDS="${2:-}"; shift 2 2>/dev/null || usage ;;
    --grace-seconds) GRACE_SECONDS="${2:-}"; shift 2 2>/dev/null || usage ;;
    --artifact) ARTIFACT_OVERRIDE="${2:-}"; shift 2 2>/dev/null || usage ;;
    -h | --help) usage 0 ;;
    *)
      if [ -z "$GAME_IN" ]; then
        GAME_IN="$1"
        shift
      else
        echo "smoke_player: unexpected positional argument: $1" >&2
        usage
      fi
      ;;
  esac
done

[ -n "$GAME_IN" ] || usage
[ -d "$GAME_IN" ] || {
  echo "smoke_player: game directory not found: $GAME_IN" >&2
  exit 2
}
GAME="$(cd "$GAME_IN" && pwd)"
SPEC="${SPEC:-$GAME/spec.json}"
[ -f "$SPEC" ] || {
  echo "smoke_player: missing spec: $SPEC" >&2
  exit 2
}
case "$PLAY_SECONDS" in ''|*[!0-9]*) echo "smoke_player: invalid --play-seconds: $PLAY_SECONDS" >&2; exit 2 ;; esac
case "$WARMUP_SECONDS" in ''|*[!0-9.]*) echo "smoke_player: invalid --warmup-seconds: $WARMUP_SECONDS" >&2; exit 2 ;; esac
case "$GRACE_SECONDS" in ''|*[!0-9.]*) echo "smoke_player: invalid --grace-seconds: $GRACE_SECONDS" >&2; exit 2 ;; esac

# Spec fallback: the 2.1 fixture has target_fps but no 2.2 artifact field.
SPEC_LINE="$(python3 - "$SPEC" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as handle:
    spec = json.load(handle)
if not isinstance(spec, dict):
    raise SystemExit("smoke_player: spec root is not an object")
slug = spec.get("slug")
if not isinstance(slug, str) or not slug:
    raise SystemExit("smoke_player: spec slug is missing")
fps = spec.get("target_fps", 60)
try:
    fps = int(fps)
except (TypeError, ValueError):
    raise SystemExit(f"smoke_player: invalid target_fps {fps!r}")
if fps not in (30, 60):
    raise SystemExit(f"smoke_player: unsupported target_fps {fps} (only 30 or 60 are defined)")
artifact = spec.get("artifact") or ""
if isinstance(artifact, dict):
    artifact = artifact.get("path") or ""
if not isinstance(artifact, str):
    raise SystemExit("smoke_player: spec artifact must be a path string when present")
print("\t".join((slug, str(fps), artifact)))
PY
)"
IFS=$'\t' read -r SLUG TARGET_FPS SPEC_ARTIFACT <<<"$SPEC_LINE"
[ -n "$SLUG" ] && [ -n "$TARGET_FPS" ] || {
  echo "smoke_player: could not parse slug/target_fps from $SPEC" >&2
  exit 2
}

if [ -n "$ARTIFACT_OVERRIDE" ]; then
  ARTIFACT="$ARTIFACT_OVERRIDE"
  case "$ARTIFACT" in /*) ;; *) ARTIFACT="$REPO_ROOT/$ARTIFACT" ;; esac
elif [ -n "$SPEC_ARTIFACT" ]; then
  ARTIFACT="$SPEC_ARTIFACT"
  case "$ARTIFACT" in /*) ;; *) ARTIFACT="$REPO_ROOT/$ARTIFACT" ;; esac
elif [ -f "$GAME/Builds/$SLUG.x86_64" ]; then
  # Precedence: --artifact > spec.artifact > $GAME/Builds/<slug>.x86_64 >
  # $REPO_ROOT/Builds/<slug>.x86_64. A's game-local build is picked up by the
  # exact one-argument invocation.
  ARTIFACT="$GAME/Builds/$SLUG.x86_64"
else
  ARTIFACT="$REPO_ROOT/Builds/$SLUG.x86_64"
fi

SMOKE_DIR="$GAME/evidence/smoke"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "smoke_player: DRY RUN (no Unity player will be launched)"
  echo "  game=$GAME"
  echo "  spec=$SPEC"
  echo "  slug=$SLUG target_fps=$TARGET_FPS"
  echo "  artifact=$ARTIFACT"
  [ -x "$ARTIFACT" ] && echo "  artifact executable=yes" || echo "  artifact executable=NO (real run would exit 3)"
  echo "  runs=3 play_seconds=$PLAY_SECONDS warmup=$WARMUP_SECONDS grace=$GRACE_SECONDS"
  echo "  thresholds: min_frames=$([ "$TARGET_FPS" -eq 60 ] && echo 3600 || echo 1800) p95_max=$([ "$TARGET_FPS" -eq 60 ] && echo 16.7 || echo 33.3)ms"
  for i in 1 2 3; do
    echo "  planned run$i: $ARTIFACT -probe-out $SMOKE_DIR/run$i.json -probe-run-id DRY-RUN-r$i -probe-nonce DRY-RUN-NONCE-r$i ... -screen-fullscreen 1 -screen-width 1920 -screen-height 1080 -logFile $SMOKE_DIR/run$i.log"
  done
  echo "smoke_player: DRY RUN complete; this is not acceptance evidence"
  exit 0
fi

[ -x "$ARTIFACT" ] || {
  echo "smoke_player: artifact missing or not executable: $ARTIFACT" >&2
  echo "smoke_player: run scripts/build.sh \"$GAME\" first; no smoke run was attempted" >&2
  exit 3
}

mkdir -p "$SMOKE_DIR"

# Native display requirement: 1920x1080 player output is impossible on a smaller screen.
if ! python3 "$REPO_ROOT/scripts/smoke_window.py" status \
    --require-width 1920 --require-height 1080 >"$SMOKE_DIR/display.json"; then
  echo "smoke_player: display preflight failed; need an X display of at least 1920x1080" >&2
  cat "$SMOKE_DIR/display.json" >&2 || true
  exit 3
fi

# Refuse to run beside another Unity player or an open Unity Editor.
# Scan /proc/<pid>/exe so the guard cannot match its own arguments.
assert_no_conflicts() {
  local conflicts
  conflicts="$(python3 - "$ARTIFACT" <<'PY'
import os, sys
artifact = os.path.realpath(sys.argv[1])
artifact_base = os.path.basename(artifact)
self_pid = os.getpid()
conflicts = []
for name in os.listdir("/proc"):
    if not name.isdigit():
        continue
    pid = int(name)
    if pid == self_pid:
        continue
    try:
        exe = os.readlink(f"/proc/{pid}/exe")
    except OSError:
        continue
    real = os.path.realpath(exe)
    kind = None
    if real == artifact:
        kind = "same-artifact"
    elif os.path.basename(real) == artifact_base:
        kind = "other-player"
    elif real.endswith("/Editor/Unity"):
        kind = "unity-editor"
    if kind:
        conflicts.append(f"{pid}:{kind}:{real}")
        if len(conflicts) >= 5:
            break
print("\n".join(conflicts))
PY
)"
  if [ -n "$conflicts" ]; then
    echo "smoke_player: Unity player/Editor conflict; refusing to run on :0:" >&2
    printf '%s\n' "$conflicts" >&2
    echo "smoke_player: wait until B's play_verify player and all Unity Editors are closed" >&2
    return 1
  fi
  return 0
}
assert_no_conflicts || exit 3

rm -f "$SMOKE_DIR"/run1.json "$SMOKE_DIR"/run2.json "$SMOKE_DIR"/run3.json \
      "$SMOKE_DIR"/run1.meta.json "$SMOKE_DIR"/run2.meta.json "$SMOKE_DIR"/run3.meta.json \
      "$SMOKE_DIR"/run1.log "$SMOKE_DIR"/run2.log "$SMOKE_DIR"/run3.log \
      "$SMOKE_DIR"/smoke.json

SCRIPT_START_UTC="$(python3 -c 'import datetime; print(datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00","Z"))')"

assert_smoke_json_fresh() {
  python3 - "$SMOKE_DIR/smoke.json" "$SCRIPT_START_UTC" <<'PY'
import json
import sys
from datetime import datetime

path, script_start = sys.argv[1], sys.argv[2]
try:
    with open(path, "r", encoding="utf-8") as handle:
        document = json.load(handle)
except Exception as exc:
    print(f"smoke_player: fresh smoke.json missing/unreadable: {path}: {exc}", file=sys.stderr)
    raise SystemExit(1)
generated = document.get("generated_at_utc")
try:
    generated_dt = datetime.fromisoformat(str(generated).replace("Z", "+00:00"))
    start_dt = datetime.fromisoformat(script_start.replace("Z", "+00:00"))
except Exception as exc:
    print(f"smoke_player: smoke.json generated_at is invalid: {generated!r}: {exc}", file=sys.stderr)
    raise SystemExit(1)
if generated_dt < start_dt:
    print(
        f"smoke_player: stale smoke.json: generated_at={generated} is before script start={script_start}",
        file=sys.stderr,
    )
    raise SystemExit(1)
if document.get("gate") != "S8":
    print(f"smoke_player: smoke.json gate is {document.get('gate')!r}, expected 'S8'", file=sys.stderr)
    raise SystemExit(1)
PY
}

echo "smoke_player: S8 start=$SCRIPT_START_UTC target_fps=$TARGET_FPS artifact=$ARTIFACT"

RUN_LAUNCH_FAILURES=0
for i in 1 2 3; do
  assert_no_conflicts || {
    echo "smoke_player: aborting before run $i: another Unity player/Editor appeared on :0" >&2
    exit 3
  }
  GENERATED="$(python3 - "$i" <<'PY'
import datetime, secrets, sys
index = int(sys.argv[1])
stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
random = secrets.token_hex(8)
print("\t".join((f"smoke-{stamp}-r{index}-{random}", f"smoke-r{index}-{stamp}-{random}")))
PY
)"
  NONCE="${GENERATED%%$'\t'*}"
  RUN_ID="${GENERATED##*$'\t'}"
  [ -n "$NONCE" ] && [ -n "$RUN_ID" ] || {
    echo "smoke_player: could not generate a fresh nonce for run $i" >&2
    exit 3
  }

  echo "smoke_player: run $i/3 nonce=$NONCE (full ${PLAY_SECONDS}s play window)"
  RUN_RC=0
  python3 "$REPO_ROOT/scripts/smoke_launch.py" run \
    --artifact "$ARTIFACT" \
    --probe-out "$SMOKE_DIR/run$i.json" \
    --meta "$SMOKE_DIR/run$i.meta.json" \
    --log "$SMOKE_DIR/run$i.log" \
    --run-id "$RUN_ID" \
    --nonce "$NONCE" \
    --product "$SLUG" \
    --run-index "$i" \
    --play-seconds "$PLAY_SECONDS" \
    --grace-seconds "$GRACE_SECONDS" \
    --warmup-seconds "$WARMUP_SECONDS" \
    --script-started "$SCRIPT_START_UTC" || RUN_RC=$?
  if [ "$RUN_RC" -ne 0 ]; then
    RUN_LAUNCH_FAILURES=$((RUN_LAUNCH_FAILURES + 1))
    echo "smoke_player: run $i launcher exit $RUN_RC (continuing so all three full durations are attempted)" >&2
  fi
done

# Redact any CLI auth flags that might appear in player/launcher logs.
for log in "$SMOKE_DIR"/run1.log "$SMOKE_DIR"/run2.log "$SMOKE_DIR"/run3.log; do
  [ -f "$log" ] || continue
  python3 - "$log" <<'PY'
import re, sys
path = sys.argv[1]
with open(path, "rb") as handle:
    text = handle.read().decode("utf-8", "replace")
text = re.sub(r"(-accessToken[ =:]+)([^ \"'\n]+)", r"\1[REDACTED]", text)
text = re.sub(r"(-hubSessionId[ =:]+)([^ \"'\n]+)", r"\1[REDACTED]", text)
with open(path, "w", encoding="utf-8") as handle:
    handle.write(text)
PY
done

STATS_RC=0
python3 "$REPO_ROOT/scripts/smoke_stats.py" --game "$GAME" --spec "$SPEC" || STATS_RC=$?
FRESH_RC=0
assert_smoke_json_fresh || FRESH_RC=$?
if [ "$STATS_RC" -ne 0 ] || [ "$FRESH_RC" -ne 0 ] || [ "$RUN_LAUNCH_FAILURES" -ne 0 ]; then
  echo "smoke_player: FAIL S8 (stats_rc=$STATS_RC fresh_rc=$FRESH_RC launcher_failures=$RUN_LAUNCH_FAILURES/3)" >&2
  if [ "$RUN_LAUNCH_FAILURES" -ne 0 ] && [ "$STATS_RC" -eq 0 ]; then
    echo "smoke_player: launcher/player failures are fatal even when probe metrics look valid" >&2
  fi
  python3 - "$SMOKE_DIR/smoke.json" <<'PY' >&2 || true
import json, sys
path = sys.argv[1]
try:
    document = json.load(open(path))
except Exception as exc:
    print(f"smoke_player: could not summarize {path}: {exc}")
    raise SystemExit(0)
for failure in document.get("failures", []):
    print(f"  - {failure}")
print(f"smoke_player: smoke.json status={document.get('status')} gate={document.get('gate')}")
PY
  exit 1
fi

python3 - "$SMOKE_DIR/smoke.json" <<'PY'
import json, sys
document = json.load(open(sys.argv[1]))
print(
    "smoke_player: PASS S8 "
    f"target_fps={document['target_fps']} "
    f"p95_median_ms={document['p95_median_ms']:.2f} "
    f"runs={len(document['runs'])} "
    f"zero_play_frames={document['zero_play_frames']} "
    f"evidence={document['runs'][0]['probe']}"
)
PY
exit 0
