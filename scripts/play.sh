#!/usr/bin/env bash
# Phase 2.2 live-Editor gate (stalls S2/S4/S5/S7).
#
# Close a stale Editor for this game, open the game in a real GUI Editor, prove
# the Editor is ready and not batch, open the Main scene, strict-recompile, run
# the in-Editor selfcheck (input mode 1 + Main in the build list), read the
# console with a cursor, enter/leave Play mode, and close the Editor.  Then hand
# off to play_verify.sh for the standalone-player captures.  The Editor Game
# view is never used for acceptance captures.
#
# Usage: scripts/play.sh "$GAME"
#
# Evidence (under $GAME/evidence/play/):
#   live.json, live/*.json, live/*.log
#
# Exit codes: 0 pass, 2 usage, 3 live gate failed, 9 editor busy/close failed,
# plus play_verify.sh's codes.  The gate never passes a broken game.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

usage() {
  echo "usage: scripts/play.sh <game-dir>" >&2
  exit 2
}

GAME_ARG="${1:-}"
[ -n "$GAME_ARG" ] || usage
[ -d "$GAME_ARG" ] || { echo "play: no game directory '$GAME_ARG'" >&2; exit 2; }
GAME="$(cd "$GAME_ARG" && pwd -P)"
SPEC="$GAME/spec.json"
[ -f "$SPEC" ] || { echo "play: missing $SPEC" >&2; exit 2; }
SLUG="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("slug",""))' "$SPEC")"
[ -n "$SLUG" ] || { echo "play: spec has no slug" >&2; exit 2; }

EVID="$GAME/evidence/play"
LIVE="$EVID/live"
mkdir -p "$LIVE"
rm -f "$LIVE/failure.json" "$EVID/live.json" "$LIVE"/{status-pre.json,status-open.json,status-post-open.json,selfcheck.json,selfcheck-human.txt,recompile.json,console-start.json,console-get.json,console-get-tail.json,console-playmode.json,console-final.json,status-final.json,playmode-start.txt,playmode-stop.txt,playmode-probe.json,open.log,close.log,scene-list.json,scene-open.txt}
LIVE_FAILURE=""

OPEN_TIMEOUT="${PLAY_OPEN_TIMEOUT:-600}"
CLOSE_TIMEOUT="${PLAY_CLOSE_TIMEOUT:-60}"
EDITOR_OPENED=0
CLOSE_STATUS="not-needed"
PLAY_VERIFY_RC=""

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
STARTED_UTC="$(now_utc)"

set_failure() {
  local code="$1"
  local reason="${2:-live gate failed}"
  local stall="${3:-}"
  local detail="${4:-}"
  if [ -z "$LIVE_FAILURE" ]; then
    LIVE_FAILURE="$code"
    python3 - "$LIVE/failure.json" "$code" "$reason" "$stall" "$detail" <<'PY'
import json, sys, time
out, code, reason, stall, detail = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
with open(out, "w", encoding="utf-8") as handle:
    json.dump({"code": code, "stall": stall or None, "stall_detail": detail or None,
               "reason": reason,
               "at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}, handle, indent=2)
    handle.write("\n")
PY
  fi
  echo "play: $code${stall:+ (stall $stall)}${detail:+ [$detail]}: $reason" >&2
}

# --- one Editor at a time ---------------------------------------------------
status_json() {
  unity status --format json > "$1" 2>"${1%.json}.err"
  return $?
}

same_project_instance_count() {
  python3 - "$1" "$GAME" <<'PY'
import json, os, sys
path, game = sys.argv[1], os.path.realpath(sys.argv[2])
try:
    payload = json.load(open(path))
except Exception:
    print(-1); raise SystemExit(0)
if not isinstance(payload, dict):
    print(-1); raise SystemExit(0)
if payload.get("success") is True:
    data = payload.get("data") or {}
    instances = data.get("instances") or data.get("items") or []
    count = 0
    for instance in instances:
        project = instance.get("projectPath") or instance.get("project") or ""
        if project and os.path.realpath(project) == game:
            count += 1
    print(count); raise SystemExit(0)
codes = {entry.get("code") for entry in (payload.get("errors") or [])}
print(0 if "STATUS_NO_INSTANCES" in codes else -1)
PY
}

all_instance_count() {
  python3 - "$1" <<'PY'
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
print(0 if "STATUS_NO_INSTANCES" in codes else -1)
PY
}

close_this_editor() {
  if [ "$EDITOR_OPENED" -ne 1 ]; then
    return 0
  fi
  unity close "$GAME" --timeout "$CLOSE_TIMEOUT" > "$LIVE/close.log" 2>&1
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    unity close "$GAME" --force --timeout 20 >> "$LIVE/close.log" 2>&1 || true
  fi
  status_json "$LIVE/status-final.json" || true
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if [ "$(all_instance_count "$LIVE/status-final.json")" = "0" ]; then
      CLOSE_STATUS="closed"
      EDITOR_OPENED=0
      return 0
    fi
    sleep 0.5
    status_json "$LIVE/status-final.json" || true
  done
  if [ "$(all_instance_count "$LIVE/status-final.json")" != "0" ]; then
    unity close "$GAME" --force --timeout 20 >> "$LIVE/close.log" 2>&1 || true
    sleep 1
    status_json "$LIVE/status-final.json" || true
  fi
  if [ "$(all_instance_count "$LIVE/status-final.json")" = "0" ]; then
    CLOSE_STATUS="closed"
    EDITOR_OPENED=0
    return 0
  fi
  CLOSE_STATUS="still-open"
  return 1
}

build_live_json() {
  python3 - "$GAME" "$SLUG" "$LIVE" "$EVID/live.json" "$STARTED_UTC" "$LIVE_FAILURE" "$CLOSE_STATUS" "$OPEN_TIMEOUT" "$PLAY_VERIFY_RC" <<'PY'
import json, os, sys, time

game, slug, live, out, started, failure_code, close_status, open_timeout, play_verify_rc = sys.argv[1:10]
now = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())

def load(name):
    path = os.path.join(live, name)
    try:
        with open(path, "r", encoding="utf-8") as handle:
            return json.load(handle)
    except Exception:
        return None

def text(name, limit=4000):
    path = os.path.join(live, name)
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            return handle.read()[-limit:]
    except Exception:
        return None

def unwrap(payload):
    if isinstance(payload, dict) and "data" in payload and "success" in payload:
        return payload.get("data")
    return payload

status_pre = unwrap(load("status-pre.json"))
status_post = unwrap(load("status-post-open.json"))
status_final = unwrap(load("status-final.json"))
selfcheck = unwrap(load("selfcheck.json"))
recompile = unwrap(load("recompile.json"))
console_start = unwrap(load("console-start.json"))
console_get = unwrap(load("console-get.json"))
console_play = unwrap(load("console-playmode.json"))
console_final = unwrap(load("console-final.json"))
playmode_probe = unwrap(load("playmode-probe.json"))

failure = None
fpath = os.path.join(live, "failure.json")
if os.path.exists(fpath):
    try:
        failure = json.load(open(fpath, encoding="utf-8"))
    except Exception:
        failure = {"code": failure_code or "B_LIVE", "reason": "live failure recorded"}
elif failure_code:
    failure = {"code": failure_code, "reason": "live gate failed"}

instances_post = []
if isinstance(status_post, dict):
    instances_post = status_post.get("instances") or status_post.get("items") or []
instances_final = []
if isinstance(status_final, dict):
    instances_final = status_final.get("instances") or status_final.get("items") or []

self_ok = bool(selfcheck.get("ok")) if isinstance(selfcheck, dict) else False
scene = (selfcheck or {}).get("scene") or {}
project = (selfcheck or {}).get("project") or {}
input_info = (selfcheck or {}).get("input") or {}
build_info = (selfcheck or {}).get("build") or {}

recompile_ok = False
if isinstance(recompile, dict):
    recompile_ok = (recompile.get("failed") is False and
                    not recompile.get("errors") and
                    (recompile.get("summary") or {}).get("errors", 0) == 0 and
                    (recompile.get("summary") or {}).get("warnings", 0) == 0)

console_errors = None
console_warnings = None
console_entries = []
console_dropped = None
console_reset = None
console_compilation_failed = None
probe_entry = None
for payload in (console_start, console_get, console_play, console_final):
    if not isinstance(payload, dict):
        continue
    counts = payload.get("counts") or {}
    if counts:
        console_errors = counts.get("error", console_errors)
        console_warnings = counts.get("warn", console_warnings)
    if payload.get("entries"):
        console_entries.extend(payload["entries"])
    if payload.get("dropped") is not None:
        console_dropped = payload.get("dropped")
    if payload.get("reset") is not None:
        console_reset = payload.get("reset")
    gt = payload.get("groundTruth") or {}
    if "compilationFailed" in gt:
        console_compilation_failed = gt.get("compilationFailed")
if isinstance(console_final, dict):
    gt = console_final.get("groundTruth") or {}
    console_errors = gt.get("consoleErrors", console_errors)
    console_warnings = gt.get("consoleWarnings", console_warnings)
    console_compilation_failed = gt.get("compilationFailed", console_compilation_failed)
    console_dropped = console_final.get("dropped", console_dropped)
    console_reset = console_final.get("reset", console_reset)

error_entries = [
    entry for entry in console_entries
    if str(entry.get("level", entry.get("logType", ""))).lower() in ("error", "exception", "assert")
]
marker_entries = [
    entry for entry in console_entries
    if "B_LIVE_PLAYMODE" in str(entry.get("message", ""))
]
if marker_entries:
    probe_entry = marker_entries[-1]
entered_play = bool(probe_entry and "True" in str(probe_entry.get("message", "")))

playmode_start = text("playmode-start.txt", 400)
playmode_stop = text("playmode-stop.txt", 400)

passed = bool(
    failure is None and
    self_ok and
    project.get("batch_mode") is False and
    project.get("editor") is True and
    input_info.get("handler") == "1" and
    input_info.get("ok") is True and
    build_info.get("ok") is True and
    scene.get("active") == "Assets/Scenes/Main.unity" and
    scene.get("ok") is True and
    recompile_ok and
    not error_entries and
    console_errors in (0, None) and
    console_warnings in (0, None) and
    console_compilation_failed is False and
    console_dropped is False and
    console_reset is not True and
    entered_play and
    close_status == "closed"
)
try:
    play_verify_exit = int(play_verify_rc) if play_verify_rc not in (None, "") else None
except (TypeError, ValueError):
    play_verify_exit = None
if failure is not None:
    live_exit = 3
elif play_verify_exit is not None:
    live_exit = play_verify_exit
else:
    live_exit = 0

payload = {
    "schema": 1,
    "stage": "2.2",
    "slug": slug,
    "game": game,
    "started_at_utc": started,
    "finished_at_utc": now,
    "passed": passed,
    "failure": failure,
    "stall": (failure or {}).get("stall"),
    "stall_detail": (failure or {}).get("stall_detail"),
    "editor": {
        "open_timeout_seconds": int(open_timeout),
        "gui": bool(project.get("editor") is True),
        "batch_mode": project.get("batch_mode"),
        "unity_version": project.get("unity_version"),
        "pid": instances_post[0].get("pid") if instances_post else None,
        "instances_after_open": len(instances_post),
        "instances_after_close": len(instances_final),
        "closed": close_status == "closed",
        "close_status": close_status,
    },
    "scene": {
        "path": "Assets/Scenes/Main.unity",
        "active": scene.get("active"),
        "loaded": scene.get("loaded"),
        "ok": scene.get("ok"),
    },
    "recompile": {
        "strict": True,
        "ok": recompile_ok,
        "status": (recompile or {}).get("status"),
        "failed": (recompile or {}).get("failed"),
        "summary": (recompile or {}).get("summary"),
    },
    "selfcheck": {
        "ok": self_ok,
        "input_handler": input_info.get("handler"),
        "input_package": input_info.get("package"),
        "keyboard_present": input_info.get("keyboard_present"),
        "main_scene_enabled": (build_info.get("main_scene_enabled") if isinstance(build_info, dict) else None),
        "build_target": (build_info.get("active_target") if isinstance(build_info, dict) else None),
        "run_state": scene.get("run_state"),
    },
    "console": {
        "cursor_start": (console_start or {}).get("cursor"),
        "errors": console_errors,
        "warnings": console_warnings,
        "error_entries": len(error_entries),
        "entries": len(console_entries),
        "dropped": console_dropped,
        "reset": console_reset,
        "compilation_failed": console_compilation_failed,
        "playmode_probe": probe_entry.get("message") if probe_entry else None,
    },
    "playmode": {
        "start_exit": 0 if playmode_start is not None and "exit=" in playmode_start and "exit=0" in playmode_start else None,
        "stop_exit": 0 if playmode_stop is not None and "exit=0" in playmode_stop else None,
        "entered": entered_play,
        "eval_stdout": text("eval.txt", 400),
        "s2_note": "script eval prints no stdout; its Debug.Log is read with console get since cursor",
    },
    "play_verify_exit": play_verify_exit,
    "logs": {
        "open": os.path.join(live, "open.log"),
        "close": os.path.join(live, "close.log"),
        "status_pre": os.path.join(live, "status-pre.json"),
        "status_post_open": os.path.join(live, "status-post-open.json"),
        "selfcheck": os.path.join(live, "selfcheck.json"),
        "recompile": os.path.join(live, "recompile.json"),
        "console_get": os.path.join(live, "console-get.json"),
        "evidence_dir": live,
    },
    "exit_code": live_exit,
}
with open(out, "w", encoding="utf-8") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")
print(json.dumps({"passed": passed, "failure": failure, "live": out}))
PY
}

on_exit() {
  local rc=$?
  trap - EXIT
  if [ "$EDITOR_OPENED" -eq 1 ]; then
    if ! close_this_editor; then
      set_failure "B_EDITOR_CLOSE" "editor still reports instances after close"
      [ "$rc" -eq 0 ] && rc=9
    fi
  fi
  if ! build_live_json >/dev/null 2>&1; then
    set_failure "B_LIVE" "could not build live.json"
    [ "$rc" -eq 0 ] && rc=3
    build_live_json >/dev/null 2>&1 || true
  else
    LIVE_PASSED="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("passed"))' "$EVID/live.json" 2>/dev/null || echo False)"
    if [ "$rc" -eq 0 ] && [ "$LIVE_PASSED" != "True" ]; then
      set_failure "B_LIVE" "live.json passed=$LIVE_PASSED despite a zero exit"
      build_live_json >/dev/null 2>&1 || true
      rc=3
    fi
  fi
  if [ "$rc" -eq 0 ] && [ -n "$LIVE_FAILURE" ]; then
    rc=3
  fi
  exit "$rc"
}
trap on_exit EXIT

# --- 1. close a stale Editor for this game; refuse a foreign Editor ---------
status_json "$LIVE/status-pre.json" || true
SAME="$(same_project_instance_count "$LIVE/status-pre.json")"
if [ "$SAME" = "-1" ]; then
  set_failure "B_EDITOR_BUSY" "unity status was malformed or failed; refusing to guess that no Editor is open"
  exit 9
fi
if [ "$SAME" -gt 0 ]; then
  echo "play: closing $SAME stale Editor instance(s) for $SLUG"
  unity close "$GAME" --force --timeout 30 > "$LIVE/stale-close.log" 2>&1 || true
  sleep 1
  status_json "$LIVE/status-pre.json" || true
fi
ALL="$(all_instance_count "$LIVE/status-pre.json")"
if [ "$ALL" = "-1" ]; then
  set_failure "B_EDITOR_BUSY" "unity status was malformed or failed after stale close; refusing to guess"
  exit 9
fi
if [ "$ALL" -gt 0 ]; then
  set_failure "B_EDITOR_BUSY" "$ALL Editor instance(s) are open; only one Editor is allowed and a foreign Editor is not closed by play.sh"
  exit 9
fi

# --- 2. open the game in a ready GUI Editor --------------------------------
EDITOR_OPENED=1
echo "play: opening $GAME in a GUI Editor (timeout ${OPEN_TIMEOUT}s)"
unity open "$GAME" --until-ready --timeout "$OPEN_TIMEOUT" > "$LIVE/open.log" 2>&1
OPEN_RC=$?
echo "exit=$OPEN_RC" >> "$LIVE/open.log"
if [ "$OPEN_RC" -ne 0 ]; then
  set_failure "B_EDITOR_OPEN" "unity open --until-ready failed (exit $OPEN_RC); see live/open.log"
  exit 3
fi

status_json "$LIVE/status-post-open.json" || true
SAME="$(same_project_instance_count "$LIVE/status-post-open.json")"
if [ "$SAME" = "-1" ]; then
  set_failure "B_EDITOR_OPEN" "unity status after open was malformed or failed; cannot prove a ready Editor"
  exit 3
fi
if [ "$SAME" -lt 1 ]; then
  set_failure "B_EDITOR_OPEN" "Editor did not register a ready instance for $GAME"
  exit 3
fi

# --- 3. Main scene, strict recompile, selfcheck ----------------------------
unity command --project-path "$GAME" --format json scene list_open > "$LIVE/scene-list.json" 2>>"$LIVE/open.log"
SCENE_RC=$?
ACTIVE_SCENE="$(python3 - "$LIVE/scene-list.json" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception:
    print("")
    raise SystemExit(0)
items = data if isinstance(data, list) else [data]
for item in items:
    if isinstance(item, dict) and item.get("isActive"):
        print(item.get("path") or "")
        break
PY
)"
if [ "$ACTIVE_SCENE" != "Assets/Scenes/Main.unity" ]; then
  unity command --project-path "$GAME" scene open --path Assets/Scenes/Main.unity > "$LIVE/scene-open.txt" 2>&1
  SCENE_OPEN_RC=$?
  {
    echo "scene_open_exit=$SCENE_OPEN_RC"
    cat "$LIVE/scene-open.txt" 2>/dev/null || true
  } >> "$LIVE/open.log"
  if [ "$SCENE_OPEN_RC" -ne 0 ]; then
    set_failure "B_SCENE_OPEN" "could not open Assets/Scenes/Main.unity (exit $SCENE_OPEN_RC)" "S5"
    exit 3
  fi
fi

unity recompile "$GAME" --strict --timeout 180 --format json > "$LIVE/recompile.json" 2>>"$LIVE/open.log"
RECOMPILE_RC=$?
echo "recompile_exit=$RECOMPILE_RC" >> "$LIVE/open.log"
if [ "$RECOMPILE_RC" -ne 0 ]; then
  set_failure "B_RECOMPILE" "strict recompile failed (exit $RECOMPILE_RC); see live/recompile.json" "S9"
  exit 3
fi

unity command --project-path "$GAME" --format json --result-only agent selfcheck > "$LIVE/selfcheck.json" 2>>"$LIVE/open.log"
SELF_RC=$?
echo "selfcheck_exit=$SELF_RC" >> "$LIVE/open.log"
if [ "$SELF_RC" -ne 0 ]; then
  unity command --project-path "$GAME" agent selfcheck > "$LIVE/selfcheck-human.txt" 2>&1 || true
  SELF_INFO="$(python3 - "$LIVE/selfcheck-human.txt" <<'PY'
import json, re, sys
try:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except Exception:
    text = ""
fields = {}
for line in text.splitlines():
    for key in ("project", "scene", "input", "build", "packages"):
        prefix = key + ": "
        if line.startswith(prefix):
            try:
                fields[key] = json.loads(line[len(prefix):])
            except Exception:
                pass
reasons = []
if (fields.get("input") or {}).get("ok") is False:
    reasons.append(("S4", "input"))
if (fields.get("scene") or {}).get("ok") is False:
    reasons.append(("S5", "scene"))
if (fields.get("build") or {}).get("ok") is False:
    reasons.append(("S11", "build"))
if (fields.get("project") or {}).get("unity_match") is False:
    reasons.append(("S1", "unity-version"))
suffix = ""
match = re.search(r"error:\s*scaffold selfcheck failed:\s*(.*)", text)
if match:
    suffix = match.group(1).strip()
if not reasons and suffix:
    tokens = [token.strip() for token in suffix.split()]
    mapping = {"input": "S4", "scene": "S5", "build": "S11",
               "packages": "S1", "unity-version": "S1"}
    for token in tokens:
        if token in mapping:
            reasons.append((mapping[token], token))
if not reasons:
    reasons = [("S1", "selfcheck")]
print(reasons[0][0] + "|" + ",".join(detail for _stall, detail in reasons))
PY
)"
  SELF_STALL="${SELF_INFO%%|*}"
  SELF_DETAIL="${SELF_INFO#*|}"
  if [ -z "$SELF_STALL" ] || [ "$SELF_STALL" = "$SELF_INFO" ]; then
    SELF_STALL="S1"
    SELF_DETAIL="selfcheck"
  fi
  set_failure "B_SELFCHECK" "agent selfcheck failed (exit $SELF_RC); see live/selfcheck-human.txt" "$SELF_STALL" "$SELF_DETAIL"
  exit 3
fi

# --- 4. cursor-based console: start cursor, then read after each phase -----
unity command --project-path "$GAME" --format json console status > "$LIVE/console-start.json" 2>>"$LIVE/open.log"
CONSOLE_START_RC=$?
CURSOR_START="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("cursor",0))' "$LIVE/console-start.json" 2>/dev/null || echo 0)"
echo "console_start_exit=$CONSOLE_START_RC cursor=$CURSOR_START" >> "$LIVE/open.log"
if [ "$CONSOLE_START_RC" -ne 0 ]; then
  set_failure "B_CONSOLE" "console status failed (exit $CONSOLE_START_RC)" "S2"
  exit 3
fi

unity command --project-path "$GAME" --format json console get -- --since "$CURSOR_START" > "$LIVE/console-get.json" 2>>"$LIVE/open.log"
CONSOLE_GET_RC=$?
echo "console_get_exit=$CONSOLE_GET_RC" >> "$LIVE/open.log"

# --- 5. enter Play mode and prove it via the console (S2) ------------------
unity command --project-path "$GAME" editor.playmode start > "$LIVE/playmode-start.txt" 2>>"$LIVE/open.log"
PM_START_RC=$?
echo "exit=$PM_START_RC" >> "$LIVE/playmode-start.txt"
if [ "$PM_START_RC" -ne 0 ]; then
  set_failure "B_PLAYMODE_START" "editor.playmode start failed (exit $PM_START_RC)" "S2"
  exit 3
fi

# Pipeline can be briefly unavailable during the play-mode domain reload.
PROBE_OK=0
for _ in 1 2 3 4 5 6; do
  sleep 1
  unity command --project-path "$GAME" script eval \
    --code 'UnityEngine.Debug.Log("B_LIVE_PLAYMODE isPlaying=" + UnityEditor.EditorApplication.isPlaying);' \
    > "$LIVE/eval.txt" 2>>"$LIVE/open.log"
  EVAL_RC=$?
  echo "eval_exit=$EVAL_RC" >> "$LIVE/open.log"
  [ "$EVAL_RC" -ne 0 ] && continue
  unity command --project-path "$GAME" --format json console get -- --since "$CURSOR_START" > "$LIVE/console-playmode.json" 2>>"$LIVE/open.log"
  CONSOLE_PLAY_RC=$?
  if [ "$CONSOLE_PLAY_RC" -eq 0 ] && python3 - "$LIVE/console-playmode.json" <<'PY'
import json, sys
try:
    payload = json.load(open(sys.argv[1]))
except Exception:
    raise SystemExit(1)
for entry in payload.get("entries", []):
    if "B_LIVE_PLAYMODE" in str(entry.get("message", "")) and "True" in str(entry.get("message", "")):
        raise SystemExit(0)
raise SystemExit(1)
PY
  then
    PROBE_OK=1
    break
  fi
done
if [ "$PROBE_OK" -ne 1 ]; then
  set_failure "B_PLAYMODE_PROBE" "Play mode did not report isPlaying=True through console get" "S2"
  exit 3
fi

unity command --project-path "$GAME" editor.playmode stop > "$LIVE/playmode-stop.txt" 2>>"$LIVE/open.log"
PM_STOP_RC=$?
echo "exit=$PM_STOP_RC" >> "$LIVE/playmode-stop.txt"
if [ "$PM_STOP_RC" -ne 0 ]; then
  set_failure "B_PLAYMODE_STOP" "editor.playmode stop failed (exit $PM_STOP_RC)" "S2"
  exit 3
fi
sleep 1

# --- 6. final cursor read and close --------------------------------------
unity command --project-path "$GAME" --format json console status > "$LIVE/console-final.json" 2>>"$LIVE/open.log"
CONSOLE_FINAL_RC=$?
echo "console_final_exit=$CONSOLE_FINAL_RC" >> "$LIVE/open.log"
if [ "$CONSOLE_FINAL_RC" -ne 0 ]; then
  set_failure "B_CONSOLE" "final console status failed (exit $CONSOLE_FINAL_RC)" "S2"
  exit 3
fi
CURSOR_FINAL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("cursor",0))' "$LIVE/console-final.json" 2>/dev/null || echo 0)"
echo "console_final_cursor=$CURSOR_FINAL" >> "$LIVE/open.log"
# Read the whole window since the first cursor, not only entries after the final
# status cursor (F4).
unity command --project-path "$GAME" --format json console get -- --since "$CURSOR_START" > "$LIVE/console-get-tail.json" 2>>"$LIVE/open.log"
CONSOLE_TAIL_RC=$?
echo "console_get_tail_exit=$CONSOLE_TAIL_RC since=$CURSOR_START" >> "$LIVE/open.log"
if [ "$CONSOLE_TAIL_RC" -ne 0 ]; then
  set_failure "B_CONSOLE" "final console get failed (exit $CONSOLE_TAIL_RC)" "S2"
  exit 3
fi

if ! close_this_editor; then
  set_failure "B_EDITOR_CLOSE" "editor did not close; instances remain"
  exit 9
fi

# Explicit postconditions before handoff: selfcheck GUI, clean recompile, clean
# final console (errors/reset/dropped/stale compile), no error entries since the
# first cursor.  Return distinct codes so the failure stays mapped (F2/F4).
python3 - "$LIVE" <<'PY'
import json, os, sys
live = sys.argv[1]

def load(name):
    try:
        return json.load(open(os.path.join(live, name)))
    except Exception:
        return None

def unwrap(payload):
    if isinstance(payload, dict) and "data" in payload and "success" in payload:
        return payload.get("data")
    return payload

selfcheck = unwrap(load("selfcheck.json"))
project = (selfcheck or {}).get("project") or {}
if not (isinstance(selfcheck, dict) and selfcheck.get("ok") is True and
        project.get("batch_mode") is False and project.get("editor") is True):
    print("SELFCHECK: ok/batch_mode/editor postcondition failed", file=sys.stderr)
    raise SystemExit(4)

recompile = unwrap(load("recompile.json"))
summary = (recompile or {}).get("summary") or {}
if not (isinstance(recompile, dict) and recompile.get("failed") is False and
        not recompile.get("errors") and summary.get("errors", -1) == 0 and
        summary.get("warnings", -1) == 0):
    print("RECOMPILE: failed/errors/warnings postcondition failed", file=sys.stderr)
    raise SystemExit(9)

for name in ("console-start.json", "console-get.json", "console-playmode.json",
             "console-final.json", "console-get-tail.json"):
    payload = load(name)
    if not isinstance(payload, dict):
        print(f"CONSOLE: missing or malformed {name}", file=sys.stderr)
        raise SystemExit(2)
    for entry in payload.get("entries", []):
        if str(entry.get("level", entry.get("logType", ""))).lower() in ("error", "exception", "assert"):
            print(f"CONSOLE: error entry in {name}: {entry.get('message')}", file=sys.stderr)
            raise SystemExit(2)

final = load("console-final.json") or {}
gt = final.get("groundTruth") or {}
if gt.get("consoleErrors", -1) != 0:
    print(f"CONSOLE: groundTruth.consoleErrors={gt.get('consoleErrors')}", file=sys.stderr)
    raise SystemExit(2)
if gt.get("consoleWarnings", -1) != 0:
    print(f"CONSOLE: groundTruth.consoleWarnings={gt.get('consoleWarnings')}", file=sys.stderr)
    raise SystemExit(2)
if gt.get("compilationFailed") is not False:
    print(f"CONSOLE: compilationFailed={gt.get('compilationFailed')}", file=sys.stderr)
    raise SystemExit(2)
if final.get("reset") is True:
    print("CONSOLE: cursor reset", file=sys.stderr)
    raise SystemExit(2)
if final.get("dropped") is True:
    print("CONSOLE: cursor dropped entries", file=sys.stderr)
    raise SystemExit(2)
PY
POSTCHECK_RC=$?
case "$POSTCHECK_RC" in
  0) ;;
  4) set_failure "B_SELFCHECK" "explicit postcondition failed: selfcheck ok/batch_mode/editor" "S4"; exit 3 ;;
  9) set_failure "B_RECOMPILE" "explicit postcondition failed: strict recompile failed/errors/warnings" "S9"; exit 3 ;;
  2) set_failure "B_CONSOLE" "explicit postcondition failed: console errors/reset/dropped/compile" "S2"; exit 3 ;;
  *) set_failure "B_LIVE" "explicit live postcondition check failed (exit $POSTCHECK_RC)"; exit 3 ;;
esac

echo "play: live gate passed; handing off to play_verify.sh"
bash "$SCRIPT_DIR/play_verify.sh" "$GAME"
PV_RC=$?
PLAY_VERIFY_RC="$PV_RC"
echo "play_verify_exit=$PV_RC" >> "$LIVE/open.log"
exit "$PV_RC"
