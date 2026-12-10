#!/usr/bin/env bash
# Phase 2.2 native player capture (stalls S3/S6/S10/S12/S13).
#
# Launch the built StandaloneLinux64 player at a real 1920x1080 popup window,
# locate/resize the X11 client, park the pointer, drive the six acceptance
# states with real XTEST keys, and capture six native PNGs plus a 20 s clip.
# Each state is accepted only after the RunProbe JSON reports it.  The Editor
# Game view is never used.
#
# On the empty scaffold Play/Win/Lose/Restart are unreachable.  The script
# records the native title shot, fails with named S3, and refuses to fabricate
# the other states.
#
# Usage: scripts/play_verify.sh "$GAME"
#
# Evidence (under $GAME/evidence/play/):
#   play.json, captures.json, captures/{title,play,win,restart_play,lose,restart}.png,
#   clip.mp4, runprobe.json, window.json, sequence.jsonl, player.log, logs.
#
# Exit codes: 0 pass, 2 usage, 4 no player (S11), 5 accepted-state failure (S3),
# 6 XTEST unavailable (S6), 7 window/native display failure (S10/S12),
# 8 player/probe failure, 9 editor busy, 10 artifact identity mismatch (B_ARTIFACT),
# 11 derived play.json did not pass (B_PLAY_JSON).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

usage() {
  echo "usage: scripts/play_verify.sh <game-dir>" >&2
  exit 2
}

GAME_ARG="${1:-}"
[ -n "$GAME_ARG" ] || usage
[ -d "$GAME_ARG" ] || { echo "play_verify: no game directory '$GAME_ARG'" >&2; exit 2; }
GAME="$(cd "$GAME_ARG" && pwd -P)"
SPEC="$GAME/spec.json"
[ -f "$SPEC" ] || { echo "play_verify: missing $SPEC" >&2; exit 2; }
SLUG="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("slug",""))' "$SPEC")"
SLUG="${SLUG:-$(basename "$GAME")}"
TARGET_FPS="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("target_fps",60))' "$SPEC" 2>/dev/null || echo 60)"
ARTIFACT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("artifact","") or "")' "$SPEC" 2>/dev/null || true)"
ARTIFACT_SHA_DECLARED="${PLAY_ARTIFACT_SHA_DECLARED:-}"
ARTIFACT_TREE_DECLARED="${PLAY_ARTIFACT_TREE_DECLARED:-}"
ARTIFACT_SOURCE_REVISION="${PLAY_ARTIFACT_SOURCE_REVISION:-}"
ARTIFACT_IDENTITY_PATH="${PLAY_ARTIFACT_IDENTITY_PATH:-ARTIFACT_IDENTITY.json}"
if [ -z "$ARTIFACT_SHA_DECLARED" ]; then
  ARTIFACT_SHA_DECLARED="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("artifact_sha256","") or "")' "$SPEC" 2>/dev/null || true)"
fi
if [ -z "$ARTIFACT_TREE_DECLARED" ]; then
  ARTIFACT_TREE_DECLARED="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("artifact_tree_sha256","") or "")' "$SPEC" 2>/dev/null || true)"
fi
if [ -z "$ARTIFACT_SOURCE_REVISION" ]; then
  ARTIFACT_SOURCE_REVISION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("artifact_source_revision","") or "")' "$SPEC" 2>/dev/null || true)"
fi

WIDTH=1920
HEIGHT=1080
MIN_CLIP=20.0
CLIP_SECONDS="${PLAY_CLIP_SECONDS:-20}"
WINDOW_TIMEOUT="${PLAY_WINDOW_TIMEOUT:-60}"
TITLE_TIMEOUT="${PLAY_TITLE_TIMEOUT:-20}"
START_TIMEOUT="${PLAY_START_TIMEOUT:-8}"
RESTART_TIMEOUT="${PLAY_RESTART_TIMEOUT:-8}"
WIN_TIMEOUT="${PLAY_WIN_TIMEOUT:-90}"
LOSE_TIMEOUT="${PLAY_LOSE_TIMEOUT:-90}"

EVID="$GAME/evidence/play"
CAP="$EVID/captures"
mkdir -p "$EVID" "$CAP"
rm -rf "$CAP"
mkdir -p "$CAP"
rm -f "$EVID/play.json" "$EVID/captures.json" "$EVID/clip.mp4" "$EVID/clip.log" \
 "$EVID/runprobe.json" "$EVID/runprobe-live.json" "$EVID/window.json" "$EVID/geometry.json" \
 "$EVID/player.raw.log" "$EVID/player.log" "$EVID/player-stdout.raw.log" "$EVID/player-stdout.log" \
 "$EVID/player-meta.json" "$EVID/player-exit.txt" "$EVID/failure.json" "$EVID/sequence.jsonl" \
 "$EVID/input.jsonl" "$EVID/input.err" "$EVID/grab.log" "$EVID/clip-command.txt" \
 "$EVID"/capture-*.json "$EVID"/png-*.json "$EVID"/wait-*.json "$EVID"/title-wait.* "$EVID"/manifest.log

STARTED_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
RUN_ID="$SLUG-play-$(date -u +%Y%m%dT%H%M%SZ)"
NONCE="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
PROBE="$EVID/runprobe-live.json"
PLAYER_LOG="$EVID/player.raw.log"
PLAYER_STDOUT="$EVID/player-stdout.raw.log"
CLIP="$EVID/clip.mp4"
WID=""
PLAYER_PID=""
PLAYER_EXIT=""
FFMPEG_PID=""

write_failure() {
  local code="$1" rc="$2" reason="$3"
  python3 - "$EVID/failure.json" "$code" "$rc" "$reason" <<'PY'
import json, sys, time
out, code, rc, reason = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
with open(out, "w", encoding="utf-8") as handle:
    json.dump({"code": code, "exit_code": int(rc), "reason": reason, "at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}, handle, indent=2)
    handle.write("\n")
PY
  echo "play_verify: $code: $reason" >&2
}

redact() {
  sed -E 's/(-accessToken[[:space:]=]+)([^[:space:]"]+)/\1[REDACTED]/g; s/(-hubSessionId[[:space:]=]+)([^[:space:]"]+)/\1[REDACTED]/g' "$1"
}

stop_clip() {
  if [ -z "$FFMPEG_PID" ]; then
    return 0
  fi
  local pid="$FFMPEG_PID"
  FFMPEG_PID=""
  if kill -0 "$pid" 2>/dev/null; then
    # The encoder was asked for exactly $CLIP_SECONDS seconds; give it that long.
    local deadline=$(( $(date +%s) + CLIP_SECONDS + 8 ))
    while kill -0 "$pid" 2>/dev/null && [ "$(date +%s)" -lt "$deadline" ]; do
      sleep 0.2
    done
    if kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
  fi
  wait "$pid" 2>/dev/null || true
}

wait_for_exit() {
  local pid="$1" seconds="$2"
  local deadline=$(( $(date +%s) + seconds ))
  while kill -0 "$pid" 2>/dev/null && [ "$(date +%s)" -lt "$deadline" ]; do
    sleep 0.2
  done
  ! kill -0 "$pid" 2>/dev/null
}

close_player() {
  if [ -z "$PLAYER_PID" ]; then
    return 0
  fi
  local pid="$PLAYER_PID"
  if kill -0 "$pid" 2>/dev/null; then
    if [ -n "$WID" ]; then
      python3 "$SCRIPT_DIR/window_ctl.py" close --id "$WID" --out "$EVID/window-close.json" >/dev/null 2>&1 || true
    fi
    if ! wait_for_exit "$pid" 10; then
      kill -TERM "$pid" 2>/dev/null || true
      if ! wait_for_exit "$pid" 5; then
        kill -KILL "$pid" 2>/dev/null || true
        wait_for_exit "$pid" 2 || true
      fi
    fi
  fi
  wait "$pid" 2>/dev/null
  PLAYER_EXIT=$?
  echo "$PLAYER_EXIT" > "$EVID/player-exit.txt"
  PLAYER_PID=""
}

copy_probe() {
  if [ -f "$PROBE" ]; then
    cp "$PROBE" "$EVID/runprobe.json"
  fi
  if [ -f "$PLAYER_LOG" ]; then
    redact "$PLAYER_LOG" > "$EVID/player.log"
    rm -f "$PLAYER_LOG"
  fi
  if [ -f "$PLAYER_STDOUT" ]; then
    redact "$PLAYER_STDOUT" > "$EVID/player-stdout.log"
    rm -f "$PLAYER_STDOUT"
  fi
}

run_manifest() {
  local failure_code="" failure_reason=""
  if [ -f "$EVID/failure.json" ]; then
    failure_code="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("code",""))' "$EVID/failure.json" 2>/dev/null || true)"
    failure_reason="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("reason",""))' "$EVID/failure.json" 2>/dev/null || true)"
  fi
  local extra=()
  if [ -n "$failure_code" ]; then
    extra=(--failure-code "$failure_code" --failure-reason "$failure_reason")
  fi
  python3 "$SCRIPT_DIR/capture_report.py" manifest \
    --dir "$CAP" \
    --states title,play,win,restart_play,lose,restart \
    --clip "$CLIP" \
    --width "$WIDTH" --height "$HEIGHT" --min-clip "$MIN_CLIP" \
    --out "$EVID/captures.json" \
    "${extra[@]}" > "$EVID/manifest.log" 2>&1
  local rc=$?
  echo "manifest_exit=$rc" >> "$EVID/manifest.log"
  return $rc
}

write_play_json() {
  local outer_rc="$1"
  python3 - "$GAME" "$SLUG" "$WIDTH" "$HEIGHT" "$TARGET_FPS" "$STARTED_UTC" "$RUN_ID" "$NONCE" \
    "$EVID" "$outer_rc" <<'PY'
import json, os, sys, time

(game, slug, width, height, target_fps, started, run_id, nonce, evid, outer_rc) = sys.argv[1:11]
width, height, target_fps, outer_rc = int(width), int(height), int(float(target_fps)), int(outer_rc)
now = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())

def load(name):
    try:
        with open(os.path.join(evid, name), "r", encoding="utf-8") as handle:
            return json.load(handle)
    except Exception:
        return None

def read_text(name, limit=3000):
    try:
        with open(os.path.join(evid, name), "r", encoding="utf-8", errors="replace") as handle:
            return handle.read()[-limit:]
    except Exception:
        return None

meta = load("player-meta.json") or {}
probe = load("runprobe.json")
captures = load("captures.json") or {}
window = load("window.json") or {}
failure = load("failure.json")
exit_text = read_text("player-exit.txt", 20) or ""
try:
    player_exit = int(exit_text.strip())
except ValueError:
    player_exit = None
sequence = []
try:
    with open(os.path.join(evid, "sequence.jsonl"), "r", encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if line:
                sequence.append(json.loads(line))
except Exception:
    pass

resolution = (probe or {}).get("resolution") or {}
probe_native = bool(
    probe and
    probe.get("editor") is False and
    int(resolution.get("width", -1)) == width and
    int(resolution.get("height", -1)) == height and
    "fullscreen" not in str(resolution.get("mode", "")).lower()
)
nonce_ok = bool(probe and probe.get("nonce_present") and probe.get("nonce") == nonce)
final_ok = bool(probe and probe.get("final"))
play_entries = (probe or {}).get("play_entries", 0)
run_serial = (probe or {}).get("run_serial", 0)
captures_passed = bool(captures.get("passed"))
clip = captures.get("clip") or {}
checks = captures.get("checks") or {}

passed = bool(
    failure is None and
    captures_passed and
    probe_native and
    nonce_ok and
    final_ok and
    play_entries == 3 and
    run_serial == 3 and
    len(sequence) == 6 and
    outer_rc == 0
)
if failure is None and not passed:
    failure = {
        "code": "S3",
        "reason": "native capture set, probe binding or state sequence invalid",
    }

payload = {
    "schema": 1,
    "stage": "2.2",
    "slug": slug,
    "game": game,
    "started_at_utc": started,
    "finished_at_utc": now,
    "passed": passed,
    "failure": failure,
    "artifact": meta.get("artifact"),
    "artifact_sha256": meta.get("artifact_sha256"),
    "artifact_tree_sha256": meta.get("artifact_tree_sha256"),
    "artifact_files": meta.get("artifact_files"),
    "artifact_sha256_declared": meta.get("artifact_sha256_declared"),
    "artifact_tree_sha256_declared": meta.get("artifact_tree_sha256_declared"),
    "artifact_tree_method": meta.get("artifact_tree_method"),
    "artifact_sha_matches_declared": meta.get("artifact_sha_matches_declared"),
    "artifact_tree_matches_declared": meta.get("artifact_tree_matches_declared"),
    "artifact_identity_note": meta.get("artifact_identity_note"),
    "source_revision": meta.get("source_revision"),
    "artifact_identity": meta.get("artifact_identity"),
    "target_fps": target_fps,
    "native": {
        "required_width": width,
        "required_height": height,
        "fullscreen": False,
        "window": window,
        "pointer": load("pointer.json"),
        "focus": load("focus.json"),
        "geometry": load("geometry.json"),
        "screen_capture": "X11 client drawable via GetImage; ffmpeg x11grab window_id for clip",
    },
    "player": {
        "run_id": run_id,
        "nonce": nonce,
        "pid": meta.get("pid"),
        "exit_code": player_exit,
        "launch_args": meta.get("args"),
        "log": os.path.join(evid, "player.log"),
        "log_tail": read_text("player.log", 2000),
    },
    "probe": {
        "path": os.path.join(evid, "runprobe.json"),
        "editor": (probe or {}).get("editor"),
        "batch_mode": (probe or {}).get("batch_mode"),
        "resolution": resolution,
        "nonce_present": (probe or {}).get("nonce_present"),
        "nonce_matches": nonce_ok,
        "final": (probe or {}).get("final"),
        "state": (probe or {}).get("state"),
        "play_entries": play_entries,
        "run_serial": run_serial,
        "state_transitions": (probe or {}).get("state_transitions"),
        "native": probe_native,
    },
    "sequence": sequence,
    "captures": {
        "manifest": os.path.join(evid, "captures.json"),
        "passed": captures_passed,
        "required_states": (captures.get("required") or {}).get("states"),
        "hashes": [
            {"state": entry.get("state"), "present": entry.get("present"), "width": entry.get("width"),
             "height": entry.get("height"), "sha256": entry.get("sha256"), "valid": entry.get("valid")}
            for entry in (captures.get("captures") or [])
        ],
        "clip": clip,
        "checks": checks,
        "failure": captures.get("failure"),
    },
    "clip": {
        "path": os.path.join(evid, "clip.mp4"),
        "valid": clip.get("valid"),
        "duration_seconds": clip.get("duration_seconds"),
        "width": clip.get("width"),
        "height": clip.get("height"),
        "min_duration_seconds": clip.get("min_duration_seconds"),
        "log_tail": read_text("clip.log", 1500),
    },
    "exit_code": outer_rc,
}
with open(os.path.join(evid, "play.json"), "w", encoding="utf-8") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")
print(json.dumps({"passed": passed, "failure": failure, "play": os.path.join(evid, "play.json")}))
PY
}

cleanup() {
  local rc=$?
  trap - EXIT
  stop_clip
  close_player
  copy_probe
  if [ -z "$(ls -A "$CAP" 2>/dev/null)" ]; then
    :
  fi
  if ! run_manifest; then
    if [ "$rc" -eq 0 ]; then
      write_failure "S3" 5 "native capture validation failed; see captures.json"
      rc=5
    fi
  fi
  write_play_json "$rc" >/dev/null 2>&1 || true
  exit "$rc"
}
trap cleanup EXIT

fail() {
  local code="$1" rc="$2" reason="$3"
  write_failure "$code" "$rc" "$reason"
  exit "$rc"
}

# --- 0. guards and player discovery ----------------------------------------
if ! python3 - "$SCRIPT_DIR" <<'PY'
import importlib.util, sys
for module in ("Xlib", "PIL", "numpy"):
    if importlib.util.find_spec(module) is None:
        print(f"play_verify: missing python module {module}", file=sys.stderr)
        raise SystemExit(1)
from Xlib import display
from Xlib.ext import xtest
try:
    d = display.Display()
except Exception as exc:
    print(f"play_verify: DISPLAY unavailable: {exc}", file=sys.stderr)
    raise SystemExit(1)
root = d.screen().root
if d.screen().width_in_pixels < 1920 or d.screen().height_in_pixels < 1080:
    print(
        f"play_verify: display {d.screen().width_in_pixels}x{d.screen().height_in_pixels} "
        "cannot host native 1920x1080 acceptance",
        file=sys.stderr,
    )
    raise SystemExit(1)
if not d.has_extension("XTEST"):
    print("play_verify: XTEST extension missing", file=sys.stderr)
    raise SystemExit(1)
PY
then
  fail "S6" 6 "X11 display or XTEST is unavailable; native input cannot be driven"
fi

if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
  fail "S3" 5 "ffmpeg/ffprobe missing; the 20 s native clip cannot be validated"
fi

# A foreign player would share :0 and make captures ambiguous.  Fail before it.
OTHER_PLAYER="$(python3 - <<'PY'
import os
found = []
for pid in os.listdir("/proc"):
    if not pid.isdigit():
        continue
    try:
        cmd = open(f"/proc/{pid}/cmdline", "rb").read().replace(b"\0", b" ").decode("utf-8", "replace")
    except Exception:
        continue
    if "-probe-out" in cmd or "-screen-fullscreen" in cmd:
        found.append({"pid": int(pid), "cmd": cmd[:300]})
print(__import__("json").dumps(found))
PY
)"
if [ "$OTHER_PLAYER" != "[]" ]; then
  fail "B_PLAYER_BUSY" 8 "another player is running on :0; native captures must be exclusive: $OTHER_PLAYER"
fi

# The Editor must be closed before the standalone launch.  A malformed status
# is not "zero instances"; only STATUS_NO_INSTANCES proves an empty set (F7).
unity status --format json > "$EVID/status-pre.json" 2>/dev/null || true
EDITORS="$(python3 - "$EVID/status-pre.json" <<'PY'
import json, sys
try:
    payload = json.load(open(sys.argv[1]))
except Exception:
    print(-1); raise SystemExit(0)
if not isinstance(payload, dict):
    print(-1); raise SystemExit(0)
if payload.get("success") is True:
    data = payload.get("data") or {}
    instances = data.get("instances") or data.get("items") or []
    print(len(instances)); raise SystemExit(0)
codes = {entry.get("code") for entry in (payload.get("errors") or [])}
if "STATUS_NO_INSTANCES" in codes:
    print(0)
else:
    print(-1)
PY
)"
if [ "$EDITORS" = "-1" ]; then
  fail "B_EDITOR_BUSY" 9 "could not determine Editor state from unity status; refusing to launch (status-pre.json)"
elif [ "$EDITORS" != "0" ]; then
  fail "B_EDITOR_BUSY" 9 "an Editor is still open; play_verify requires it closed"
fi

CANDIDATES=()
if [ -n "$ARTIFACT" ]; then
  case "$ARTIFACT" in
    /*) CANDIDATES+=("$ARTIFACT") ;;
    *) CANDIDATES+=("$GAME/$ARTIFACT" "$REPO_ROOT/$ARTIFACT" "$GAME/Builds/$ARTIFACT" "$REPO_ROOT/Builds/$ARTIFACT") ;;
  esac
fi
CANDIDATES+=(
  "$GAME/Builds/$SLUG.x86_64"
  "$REPO_ROOT/Builds/$SLUG.x86_64"
  "$GAME/Builds/$SLUG"
  "$REPO_ROOT/Builds/$SLUG"
  "$GAME/Builds/$SLUG/$SLUG.x86_64"
  "$REPO_ROOT/Builds/$SLUG/$SLUG.x86_64"
  "$GAME/../Builds/$SLUG.x86_64"
)
PLAYER=""
for candidate in "${CANDIDATES[@]}"; do
  if [ -f "$candidate" ] && [ -x "$candidate" ]; then
    PLAYER="$(cd "$(dirname "$candidate")" && pwd -P)/$(basename "$candidate")"
    break
  fi
done
if [ -z "$PLAYER" ]; then
  fail "S11" 4 "no built player found; expected Builds/$SLUG.x86_64 (or spec.artifact). Run scripts/build.sh first"
fi

ARTIFACT_DIR="$(cd "$(dirname "$PLAYER")" && pwd -P)"
ARTIFACT_SHA="$(sha256sum "$PLAYER" | awk '{print $1}')"
ARTIFACT_TREE_SHA="$(cd "$ARTIFACT_DIR" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"
ARTIFACT_FILES="$(find "$ARTIFACT_DIR" -type f | wc -l | tr -d ' ')"
ARTIFACT_TREE_METHOD="A-build.sh: (cd Builds && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum)"
ARTIFACT_SHA_MATCH="null"
ARTIFACT_TREE_MATCH="null"
if [ -n "$ARTIFACT_SHA_DECLARED" ]; then
  if [ "$ARTIFACT_SHA" = "$ARTIFACT_SHA_DECLARED" ]; then
    ARTIFACT_SHA_MATCH="true"
  else
    ARTIFACT_SHA_MATCH="false"
    fail "B_ARTIFACT" 10 "player executable sha256 $ARTIFACT_SHA != declared $ARTIFACT_SHA_DECLARED; refusing a different artifact"
  fi
fi
if [ -n "$ARTIFACT_TREE_DECLARED" ]; then
  if [ "$ARTIFACT_TREE_SHA" = "$ARTIFACT_TREE_DECLARED" ]; then
    ARTIFACT_TREE_MATCH="true"
  else
    ARTIFACT_TREE_MATCH="false"
    fail "B_ARTIFACT" 10 "player tree sha256 $ARTIFACT_TREE_SHA != declared $ARTIFACT_TREE_DECLARED; refusing a different tree"
  fi
fi
if [ -n "$ARTIFACT_SHA_DECLARED" ] || [ -n "$ARTIFACT_TREE_DECLARED" ]; then
  ARTIFACT_IDENTITY_NOTE="declared identity supplied and matched observed artifact"
else
  ARTIFACT_IDENTITY_NOTE="no declared identity supplied; observed artifact recorded only"
fi
echo "play_verify: artifact sha256=$ARTIFACT_SHA tree_sha256=$ARTIFACT_TREE_SHA files=$ARTIFACT_FILES declared_sha=${ARTIFACT_SHA_DECLARED:-none} declared_tree=${ARTIFACT_TREE_DECLARED:-none}"

# --- 1. launch the standalone player at native 1920x1080 --------------------
echo "play_verify: launching $PLAYER"
"$PLAYER" \
  -screen-fullscreen 0 -screen-width "$WIDTH" -screen-height "$HEIGHT" -popupwindow \
  -probe-out "$PROBE" -probe-run-id "$RUN_ID" -probe-nonce "$NONCE" -logFile "$PLAYER_LOG" \
  > "$PLAYER_STDOUT" 2>&1 &
PLAYER_PID=$!

# Bind the launch record to the real player process and resolved paths (F1/F12).
python3 - "$EVID/player-meta.json" "$PLAYER" "$PLAYER_PID" "$RUN_ID" "$NONCE" "$TARGET_FPS" \
  "$WIDTH" "$HEIGHT" "$PROBE" "$PLAYER_LOG" \
  "$ARTIFACT_SHA" "$ARTIFACT_TREE_SHA" "$ARTIFACT_FILES" \
  "$ARTIFACT_SHA_DECLARED" "$ARTIFACT_TREE_DECLARED" "$ARTIFACT_TREE_METHOD" \
  "$ARTIFACT_SHA_MATCH" "$ARTIFACT_TREE_MATCH" "$ARTIFACT_IDENTITY_NOTE" \
  "$ARTIFACT_SOURCE_REVISION" "$ARTIFACT_IDENTITY_PATH" <<'PY'
import json, sys, time
(out, player, pid, run_id, nonce, fps, width, height, probe, log,
 artifact_sha, tree_sha, files, declared_sha, declared_tree, tree_method,
 sha_match, tree_match, identity_note, source_revision, identity_path) = sys.argv[1:22]

def bool_or_none(value):
    if value == "true":
        return True
    if value == "false":
        return False
    return None

args = ["-screen-fullscreen", "0", "-screen-width", width, "-screen-height", height, "-popupwindow",
        "-probe-out", probe, "-probe-run-id", run_id, "-probe-nonce", nonce,
        "-logFile", log]
with open(out, "w", encoding="utf-8") as handle:
    json.dump({
        "artifact": player,
        "artifact_sha256": artifact_sha,
        "artifact_tree_sha256": tree_sha,
        "artifact_files": int(files),
        "artifact_sha256_declared": declared_sha or None,
        "artifact_tree_sha256_declared": declared_tree or None,
        "artifact_tree_method": tree_method,
        "artifact_sha_matches_declared": bool_or_none(sha_match),
        "artifact_tree_matches_declared": bool_or_none(tree_match),
        "artifact_identity_note": identity_note,
        "source_revision": source_revision or None,
        "artifact_identity": identity_path,
        "pid": int(pid),
        "run_id": run_id,
        "nonce": nonce,
        "target_fps": int(fps),
        "args": args,
        "probe_out": probe,
        "log_file": log,
        "args_note": "resolved paths; no placeholders",
        "started_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }, handle, indent=2)
    handle.write("\n")
PY

python3 "$SCRIPT_DIR/window_ctl.py" wait \
  --pid "$PLAYER_PID" \
  --timeout "$WINDOW_TIMEOUT" --out "$EVID/window.json" > "$EVID/window-wait.txt" 2>&1
WINDOW_RC=$?
echo "window_wait_exit=$WINDOW_RC" >> "$EVID/window-wait.txt"
if [ "$WINDOW_RC" -ne 0 ]; then
  if ! kill -0 "$PLAYER_PID" 2>/dev/null; then
    fail "S11" 8 "player exited before creating a window; see player.log"
  fi
  fail "S12" 7 "could not locate the standalone player window by pid $PLAYER_PID (stall S12); see window-wait.txt"
fi
WINDOW_PID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("pid"))' "$EVID/window.json" 2>/dev/null || true)"
if [ "$WINDOW_PID" != "$PLAYER_PID" ]; then
  fail "S12" 7 "located window pid $WINDOW_PID != launched player pid $PLAYER_PID (stall S12)"
fi
WID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$EVID/window.json")"

python3 "$SCRIPT_DIR/window_ctl.py" geometry --id "$WID" --out "$EVID/geometry.json" > "$EVID/geometry.txt" 2>&1
GEO="$(cat "$EVID/geometry.txt" 2>/dev/null || true)"
GW="$(python3 -c 'import json,sys; g=json.load(open(sys.argv[1]))["geometry"]; print(g["width"])' "$EVID/geometry.json" 2>/dev/null || echo 0)"
GH="$(python3 -c 'import json,sys; g=json.load(open(sys.argv[1]))["geometry"]; print(g["height"])' "$EVID/geometry.json" 2>/dev/null || echo 0)"
if [ "$GW" != "$WIDTH" ] || [ "$GH" != "$HEIGHT" ]; then
  echo "play_verify: window is ${GW}x${GH}; requesting ${WIDTH}x${HEIGHT}" >&2
  python3 "$SCRIPT_DIR/window_ctl.py" resize --id "$WID" --width "$WIDTH" --height "$HEIGHT" \
    --out "$EVID/geometry.json" > "$EVID/geometry.txt" 2>&1
  RESIZE_RC=$?
  echo "resize_exit=$RESIZE_RC" >> "$EVID/geometry.txt"
  GW="$(python3 -c 'import json,sys; g=json.load(open(sys.argv[1]))["geometry"]; print(g["width"])' "$EVID/geometry.json" 2>/dev/null || echo 0)"
  GH="$(python3 -c 'import json,sys; g=json.load(open(sys.argv[1]))["geometry"]; print(g["height"])' "$EVID/geometry.json" 2>/dev/null || echo 0)"
  if [ "$RESIZE_RC" -ne 0 ] || [ "$GW" != "$WIDTH" ] || [ "$GH" != "$HEIGHT" ]; then
    fail "S10" 7 "player window could not be made ${WIDTH}x${HEIGHT} (stall S10: windowed player args); got ${GW}x${GH}"
  fi
fi

python3 "$SCRIPT_DIR/window_ctl.py" focus --id "$WID" --out "$EVID/focus.json" > "$EVID/focus.txt" 2>&1 || true

# Park the pointer at a recorded safe point. On this single 1920x1080 display a
# 1920x1080 player leaves no outside area, so the explicit policy is the
# top-right inside-client corner, away from the usual restart control (F10).
POINTER_VALUES="$(python3 - "$EVID/geometry.json" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception:
    print("ERR ERR ERR ERR ERR")
    raise SystemExit(0)
g = data.get("geometry") or {}
s = data.get("screen") or {}
print(g.get("client_x", 0), g.get("client_y", 0), g.get("width", 0), g.get("height", 0), s.get("width", 0), s.get("height", 0))
PY
)"
read -r CLIENT_X CLIENT_Y CLIENT_W CLIENT_H SCREEN_W SCREEN_H <<< "$POINTER_VALUES"
if [ -z "${CLIENT_X:-}" ] || [ "$CLIENT_X" = "ERR" ] || [ "$CLIENT_W" != "$WIDTH" ] || [ "$CLIENT_H" != "$HEIGHT" ]; then
  fail "S12" 7 "could not read window geometry for pointer policy"
fi
if [ "$CLIENT_X" -gt 1 ]; then
  POINTER_X=$((CLIENT_X - 2)); POINTER_Y=$((CLIENT_Y + 5)); POINTER_POLICY="left-of-client"
elif [ "$CLIENT_Y" -gt 1 ]; then
  POINTER_X=$((CLIENT_X + 5)); POINTER_Y=$((CLIENT_Y - 2)); POINTER_POLICY="above-client"
elif [ $((CLIENT_X + WIDTH)) -lt "$SCREEN_W" ]; then
  POINTER_X=$((CLIENT_X + WIDTH + 2)); POINTER_Y=$((CLIENT_Y + 5)); POINTER_POLICY="right-of-client"
elif [ $((CLIENT_Y + HEIGHT)) -lt "$SCREEN_H" ]; then
  POINTER_X=$((CLIENT_X + 5)); POINTER_Y=$((CLIENT_Y + HEIGHT + 2)); POINTER_POLICY="below-client"
else
  POINTER_X=$((CLIENT_X + WIDTH - 5)); POINTER_Y=$((CLIENT_Y + 5)); POINTER_POLICY="inside-client-top-right"
fi
python3 "$SCRIPT_DIR/window_ctl.py" park --x "$POINTER_X" --y "$POINTER_Y" \
  --policy "$POINTER_POLICY" --out "$EVID/pointer.json" > "$EVID/pointer.txt" 2>&1
PARK_RC=$?
echo "park_exit=$PARK_RC policy=$POINTER_POLICY point=${POINTER_X},${POINTER_Y}" >> "$EVID/pointer.txt"
if [ "$PARK_RC" -ne 0 ]; then
  fail "S12" 7 "pointer park failed (exit $PARK_RC) for policy $POINTER_POLICY"
fi
PARK_X="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("x"))' "$EVID/pointer.json" 2>/dev/null || true)"
PARK_Y="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("y"))' "$EVID/pointer.json" 2>/dev/null || true)"
if [ "$PARK_X" != "$POINTER_X" ] || [ "$PARK_Y" != "$POINTER_Y" ]; then
  fail "S12" 7 "pointer landed at ${PARK_X},${PARK_Y}, expected ${POINTER_X},${POINTER_Y} (policy $POINTER_POLICY)"
fi

# --- 2. wait for the probe's Title state at native resolution --------------
python3 "$SCRIPT_DIR/play_wait.py" --probe "$PROBE" --state Title \
  --expect-width "$WIDTH" --expect-height "$HEIGHT" --expect-windowed \
  --timeout "$TITLE_TIMEOUT" --json-out "$EVID/title-wait.json" > "$EVID/title-wait.txt" 2> "$EVID/title-wait.err"
TITLE_WAIT_RC=$?
if [ "$TITLE_WAIT_RC" -ne 0 ]; then
  if [ ! -f "$PROBE" ]; then
    fail "B_PROBE" 8 "RunProbe did not write a probe document; see player.log"
  fi
  LAST_STATE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("state",""))' "$PROBE" 2>/dev/null || true)"
  RES_W="$(python3 -c 'import json,sys; print((json.load(open(sys.argv[1])).get("resolution") or {}).get("width",0))' "$PROBE" 2>/dev/null || echo 0)"
  RES_H="$(python3 -c 'import json,sys; print((json.load(open(sys.argv[1])).get("resolution") or {}).get("height",0))' "$PROBE" 2>/dev/null || echo 0)"
  if [ "$RES_W" != "$WIDTH" ] || [ "$RES_H" != "$HEIGHT" ]; then
    fail "S10" 7 "probe reports ${RES_W}x${RES_H}, not native ${WIDTH}x${HEIGHT} (stall S10)"
  fi
  if [ -n "$LAST_STATE" ] && [ "$LAST_STATE" != "Title" ]; then
    fail "S13" 5 "player reached state $LAST_STATE without declared input (autostart/stray input, stall S13)"
  fi
  fail "B_PROBE" 8 "probe never reported Title within ${TITLE_TIMEOUT}s"
fi

# --- 3. helpers --------------------------------------------------------------
tap_key() {
  local key="$1"
  python3 "$SCRIPT_DIR/x11_input.py" tap "$key" --window "$WID" >> "$EVID/input.jsonl" 2>> "$EVID/input.err"
  local rc=$?
  [ "$rc" -eq 0 ] || fail "S6" 6 "XTEST tap '$key' failed"
}

hold_key() {
  local key="$1" ms="${2:-400}"
  python3 "$SCRIPT_DIR/x11_input.py" hold "$key" --window "$WID" --ms "$ms" >> "$EVID/input.jsonl" 2>> "$EVID/input.err"
  local rc=$?
  [ "$rc" -eq 0 ] || fail "S6" 6 "XTEST hold '$key' failed"
}

state_matches() {
  local state="$1" timeout="${2:-1}"
  python3 "$SCRIPT_DIR/play_wait.py" --probe "$PROBE" --state "$state" \
    --timeout "$timeout" --poll 0.1 >/dev/null 2>&1
}

wait_state() {
  local state="$1" entries="$2" serial="$3" timeout="$4" label="$5"
  python3 "$SCRIPT_DIR/play_wait.py" --probe "$PROBE" --state "$state" \
    --min-play-entries "$entries" --min-run-serial "$serial" \
    --timeout "$timeout" --json-out "$EVID/wait-$label.json" > "$EVID/wait-$label.txt" 2> "$EVID/wait-$label.err"
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    fail "S3" 5 "state $state (play_entries>=$entries, run_serial>=$serial) not reached within ${timeout}s; refusing to fabricate the $label capture"
  fi
}

record_capture() {
  local name="$1" state="$2" action="$3"
  python3 - "$EVID/sequence.jsonl" "$name" "$state" "$action" "$CAP/$name.png" "$EVID/capture-$name.json" <<'PY'
import json, os, sys, time
out, name, state, action, path, meta_path = sys.argv[1:]
meta = {}
try:
    meta = json.load(open(meta_path, encoding="utf-8"))
except Exception:
    pass
entry = {
    "name": name,
    "state": state,
    "action": action,
    "path": path,
    "present": os.path.exists(path),
    "width": meta.get("width"),
    "height": meta.get("height"),
    "sha256": meta.get("sha256"),
    "bytes": meta.get("bytes"),
    "luminance_stddev": meta.get("luminance_stddev"),
    "uniform": meta.get("uniform"),
    "captured_at_utc": meta.get("captured_at_utc") or time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
}
with open(out, "a", encoding="utf-8") as handle:
    handle.write(json.dumps(entry, sort_keys=True) + "\n")
PY
}

capture_state() {
  local name="$1" state="$2" action="$3"
  sleep 0.4
  python3 "$SCRIPT_DIR/window_ctl.py" grab --id "$WID" --width "$WIDTH" --height "$HEIGHT" \
    --out "$CAP/$name.png" --out-json "$EVID/capture-$name.json" >> "$EVID/grab.log" 2>&1
  local rc=$?
  [ "$rc" -eq 0 ] || fail "S3" 5 "native grab failed for $name (stall S3: no native capture)"
  python3 "$SCRIPT_DIR/capture_report.py" png --file "$CAP/$name.png" \
    --width "$WIDTH" --height "$HEIGHT" > "$EVID/png-$name.json" 2>&1
  local png_rc=$?
  [ "$png_rc" -eq 0 ] || fail "S3" 5 "capture $name is not exactly ${WIDTH}x${HEIGHT}"
  ACTUAL_STATE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("state",""))' "$PROBE" 2>/dev/null || true)"
  if [ "$ACTUAL_STATE" != "$state" ]; then
    fail "S3" 5 "capture $name is not state-bound: probe reports '$ACTUAL_STATE', expected '$state'"
  fi
  record_capture "$name" "$state" "$action"
  echo "play_verify: captured $name at $state"
}

drive_until() {
  local target="$1" timeout="$2" label="$3"
  local deadline=$(( $(date +%s) + timeout ))
  while [ "$(date +%s)" -lt "$deadline" ]; do
    for key in right d down s left a up w; do
      if state_matches "$target" 0.2; then
        return 0
      fi
      hold_key "$key" 400
      if state_matches "$target" 0.2; then
        return 0
      fi
      if [ "$(date +%s)" -ge "$deadline" ]; then
        return 1
      fi
    done
  done
  return 1
}

# --- 4. title and the six-state sequence -----------------------------------
wait_state "Title" 0 0 "$TITLE_TIMEOUT" "title"
capture_state "title" "Title" "boot/no-input"

echo "play_verify: recording ${CLIP_SECONDS}s clip via ffmpeg window_id=$WID"
echo "ffmpeg -f x11grab -window_id $WID -video_size ${WIDTH}x${HEIGHT} -framerate 30 -t ${CLIP_SECONDS} -> $CLIP" > "$EVID/clip-command.txt"
ffmpeg -y -hide_banner -loglevel warning \
  -f x11grab -draw_mouse 0 -framerate 30 -video_size "${WIDTH}x${HEIGHT}" \
  -window_id "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id_decimal"])' "$EVID/window.json")" \
  -i "${DISPLAY:-:0.0}" -t "$CLIP_SECONDS" \
  -c:v libx264 -preset ultrafast -pix_fmt yuv420p "$CLIP" > "$EVID/clip.log" 2>&1 &
FFMPEG_PID=$!
sleep 1
if ! kill -0 "$FFMPEG_PID" 2>/dev/null; then
  echo "play_verify: ffmpeg clip recorder exited early; clip validation will decide" >&2
  tail -20 "$EVID/clip.log" >&2 || true
fi

echo "play_verify: Space -> Playing"
tap_key space
wait_state "Playing" 1 1 "$START_TIMEOUT" "play"
capture_state "play" "Playing" "Space"

echo "play_verify: moving until Won (timeout ${WIN_TIMEOUT}s)"
if ! drive_until "Won" "$WIN_TIMEOUT" "win"; then
  fail "S3" 5 "Won state not reached in ${WIN_TIMEOUT}s of real WASD/arrow input; refusing to fabricate the win capture"
fi
capture_state "win" "Won" "movement"

echo "play_verify: R -> Playing (restart_play)"
tap_key r
wait_state "Playing" 2 2 "$RESTART_TIMEOUT" "restart-play"
capture_state "restart_play" "Playing" "R"

echo "play_verify: moving until Lost (timeout ${LOSE_TIMEOUT}s)"
if ! drive_until "Lost" "$LOSE_TIMEOUT" "lose"; then
  fail "S3" 5 "Lost state not reached in ${LOSE_TIMEOUT}s of real WASD/arrow input; refusing to fabricate the lose capture"
fi
capture_state "lose" "Lost" "movement"

echo "play_verify: R -> Playing (restart)"
tap_key r
wait_state "Playing" 3 3 "$RESTART_TIMEOUT" "restart"
capture_state "restart" "Playing" "R"

# Stray input/autostart is a real gate, not a warning (stall S13).
PLAY_ENTRIES="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("play_entries",-1))' "$PROBE" 2>/dev/null || echo -1)"
RUN_SERIAL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("run_serial",-1))' "$PROBE" 2>/dev/null || echo -1)"
if [ "$PLAY_ENTRIES" != "3" ] || [ "$RUN_SERIAL" != "3" ]; then
  fail "S13" 5 "expected exactly 3 Play entries/3 run serials after the scripted sequence; got $PLAY_ENTRIES/$RUN_SERIAL (stray input)"
fi

# --- 5. stop capture, quit player, validate --------------------------------
stop_clip
close_player
copy_probe

if [ -f "$EVID/runprobe.json" ]; then
  PROBE_EDITOR="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("editor",True))' "$EVID/runprobe.json" 2>/dev/null || echo True)"
  PROBE_FINAL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("final",False))' "$EVID/runprobe.json" 2>/dev/null || echo False)"
  PROBE_NONCE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("nonce",""))' "$EVID/runprobe.json" 2>/dev/null || true)"
  PROBE_W="$(python3 -c 'import json,sys; print((json.load(open(sys.argv[1])).get("resolution") or {}).get("width",0))' "$EVID/runprobe.json" 2>/dev/null || echo 0)"
  PROBE_H="$(python3 -c 'import json,sys; print((json.load(open(sys.argv[1])).get("resolution") or {}).get("height",0))' "$EVID/runprobe.json" 2>/dev/null || echo 0)"
  PROBE_MODE="$(python3 -c 'import json,sys; print((json.load(open(sys.argv[1])).get("resolution") or {}).get("mode",""))' "$EVID/runprobe.json" 2>/dev/null || true)"
  PROBE_FINAL_ENTRIES="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("play_entries",-1))' "$EVID/runprobe.json" 2>/dev/null || echo -1)"
  PROBE_FINAL_SERIAL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("run_serial",-1))' "$EVID/runprobe.json" 2>/dev/null || echo -1)"
  if [ "$PROBE_EDITOR" != "False" ]; then
    fail "S10" 7 "runprobe says editor=True; this is not a standalone player capture"
  fi
  if [ "$PROBE_W" != "$WIDTH" ] || [ "$PROBE_H" != "$HEIGHT" ]; then
    fail "S10" 7 "runprobe resolution ${PROBE_W}x${PROBE_H} is not native ${WIDTH}x${HEIGHT}"
  fi
  case "${PROBE_MODE,,}" in
    *fullscreen*) fail "S10" 7 "runprobe mode '$PROBE_MODE' is fullscreen; native windowed captures required" ;;
  esac
  if [ "$PROBE_FINAL_ENTRIES" != "3" ] || [ "$PROBE_FINAL_SERIAL" != "3" ]; then
    fail "S13" 5 "final probe has play_entries=$PROBE_FINAL_ENTRIES run_serial=$PROBE_FINAL_SERIAL; expected exactly 3/3 (stray input)"
  fi
  if [ "$PROBE_NONCE" != "$NONCE" ]; then
    fail "B_PROBE_NONCE" 8 "runprobe nonce does not match the launched nonce"
  fi
  if [ "$PROBE_FINAL" != "True" ]; then
    fail "B_PROBE_FINAL" 8 "runprobe did not write a final document on player quit"
  fi
fi

# The trap runs the manifest, captures.json, and play.json.  If it fails the
# native validation here, cleanup converts that into S3 and a non-zero exit.
echo "play_verify: sequence complete; validating the native capture set"
if ! run_manifest; then
  write_failure "S3" 5 "native capture manifest failed; see captures.json"
  exit 5
fi

PASSED="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("passed"))' "$EVID/captures.json" 2>/dev/null || echo False)"
if [ "$PASSED" != "True" ]; then
  fail "S3" 5 "capture manifest did not pass"
fi

# F3: never exit 0 unless the derived play.json itself says passed.
write_play_json 0 >/dev/null 2>&1
PLAY_PASSED="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("passed"))' "$EVID/play.json" 2>/dev/null || echo False)"
if [ "$PLAY_PASSED" != "True" ]; then
  write_failure "B_PLAY_JSON" 11 "play.json passed=$PLAY_PASSED after native capture validation"
  exit 5
fi

echo "play_verify: native capture passed"
exit 0
