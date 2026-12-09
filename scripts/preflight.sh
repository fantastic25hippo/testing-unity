#!/usr/bin/env bash
# Phase 0 preflight. Timebox: 3 minutes (30 s per CLI call, 3 CLI calls).
# Fatal (exit 1): no unity CLI, no Editor entry, no DISPLAY.
# Warnings only: stale auth, low disk, dirty git, missing pinned Editor/Linux64.
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO_ROOT/artifacts/phase0"
OUT="$OUT_DIR/doctor.json"
mkdir -p "$OUT_DIR"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/unity-preflight.XXXXXX")" || {
  echo "preflight: mktemp failed" >&2
  exit 1
}
trap 'rm -rf "$TMP"' EXIT

CMD_TIMEOUT="${UNITY_PREFLIGHT_TIMEOUT:-30}"
EDITOR_VERSION="${UNITY_EDITOR_VERSION:-6000.6.12f1}"

UNITY_BIN="$(command -v unity 2>/dev/null || true)"
printf '%s\n' "$UNITY_BIN" >"$TMP/unity_path"
printf '%s\n' "$EDITOR_VERSION" >"$TMP/editor_version"
printf '%s\n' "$REPO_ROOT" >"$TMP/repo_root"
printf '%s\n' "$CMD_TIMEOUT" >"$TMP/cmd_timeout"

run_cli() {
  local name="$1"
  shift
  if [ -n "$UNITY_BIN" ]; then
    timeout "$CMD_TIMEOUT" "$UNITY_BIN" "$@" >"$TMP/$name.out" 2>"$TMP/$name.err"
    local code=$?
    printf '%s\n' "$code" >"$TMP/$name.exit"
  else
    : >"$TMP/$name.out"
    printf 'unity CLI not found on PATH\n' >"$TMP/$name.err"
    printf '127\n' >"$TMP/$name.exit"
  fi
}

run_cli version --version
run_cli auth auth status --format json
run_cli editors editors --format json

# DISPLAY (printenv exits 1 when the variable is unset).
if printenv DISPLAY >"$TMP/display.out" 2>"$TMP/display.err"; then
  printf '0\n' >"$TMP/display.exit"
else
  printf '%s\n' "$?" >"$TMP/display.exit"
fi

# Disk and git are informational; neither is fatal in Phase 0.
if df -P -B1 "$REPO_ROOT" >"$TMP/df.out" 2>"$TMP/df.err"; then
  printf '0\n' >"$TMP/df.exit"
else
  printf '%s\n' "$?" >"$TMP/df.exit"
fi
df -h "$REPO_ROOT" >"$TMP/df_h.out" 2>/dev/null || true

git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD >"$TMP/branch.out" 2>"$TMP/branch.err"
branch_code=$?
if [ "$branch_code" -ne 0 ]; then
  git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD >"$TMP/branch.out" 2>"$TMP/branch.err"
  branch_code=$?
fi
printf '%s\n' "$branch_code" >"$TMP/branch.exit"
if git -C "$REPO_ROOT" rev-parse --verify HEAD >"$TMP/head.out" 2>"$TMP/head.err"; then
  printf '0\n' >"$TMP/head.exit"
else
  printf '%s\n' "$?" >"$TMP/head.exit"
fi
if git -C "$REPO_ROOT" status --porcelain=v1 >"$TMP/status.out" 2>"$TMP/status.err"; then
  printf '0\n' >"$TMP/status.exit"
else
  printf '%s\n' "$?" >"$TMP/status.exit"
fi

python3 - "$TMP" "$OUT" <<'PY'
import datetime
import json
import os
import pathlib
import sys

tmp = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])


def read_text(name):
    path = tmp / name
    if not path.exists():
        return ""
    return path.read_text(errors="replace")


def read_json(name):
    raw = read_text(name)
    try:
        return json.loads(raw), None
    except Exception as exc:  # noqa: BLE001 - recorded, not raised
        return None, f"invalid JSON: {exc}"


def exit_of(name):
    raw = read_text(name + ".exit").strip()
    try:
        return int(raw)
    except ValueError:
        return None


def stderr_of(name, limit=800):
    return read_text(name + ".err").strip()[:limit]


def truncate(value, limit=800):
    if isinstance(value, str) and len(value) > limit:
        return value[:limit] + "..."
    return value


repo_root = read_text("repo_root").strip()
editor_version = read_text("editor_version").strip()
cmd_timeout = read_text("cmd_timeout").strip()
unity_bin = read_text("unity_path").strip()

# CLI
version_exit = exit_of("version")
version = read_text("version.out").strip()
cli = {
    "command": "unity --version",
    "binary": unity_bin or None,
    "available": bool(unity_bin),
    "exit": version_exit,
    "version": truncate(version) or None,
    "ok": bool(unity_bin) and version_exit == 0,
    "timeout_seconds": int(cmd_timeout) if cmd_timeout.isdigit() else None,
}
if not unity_bin:
    cli["error"] = "unity not found on PATH"
elif version_exit != 0:
    cli["stderr"] = stderr_of("version")

# Auth (email intentionally not recorded)
auth_exit = exit_of("auth")
auth_doc, auth_parse_error = read_json("auth.out")
auth_data = (auth_doc or {}).get("data") or {}
auth = {
    "command": "unity auth status --format json",
    "exit": auth_exit,
    "loggedIn": auth_data.get("loggedIn"),
    "sessionState": auth_data.get("sessionState"),
    "mode": auth_data.get("mode"),
    "credentialSource": auth_data.get("credentialSource"),
    "ok": bool(auth_exit == 0 and auth_data.get("loggedIn")),
}
if auth_parse_error:
    auth["parse_error"] = auth_parse_error
elif auth_exit != 0:
    auth["stderr"] = stderr_of("auth")

# Editors
editors_exit = exit_of("editors")
editors_doc, editors_parse_error = read_json("editors.out")
editors_data = (editors_doc or {}).get("data") or {}
items = editors_data.get("items") or []
reported_total = editors_data.get("total")
total = reported_total if isinstance(reported_total, int) else len(items)
pinned = None
for item in items:
    if str(item.get("version")) == editor_version:
        pinned = item
        break
pinned_location = (pinned or {}).get("location")
pinned_location_exists = bool(pinned_location) and os.path.isfile(pinned_location)
playback_engines = None
linux64_playback_engine = False
if pinned_location:
    playback_engines = str(pathlib.Path(pinned_location).parent / "Data" / "PlaybackEngines")
    linux64_playback_engine = os.path.isdir(
        os.path.join(playback_engines, "LinuxStandaloneSupport")
    )
editors = {
    "command": "unity editors --format json",
    "exit": editors_exit,
    "ok": total > 0,
    "total": total,
    "versions": [str(item.get("version")) for item in items if item.get("version")],
    "pinned": editor_version,
    "pinned_present": pinned is not None,
    "pinned_location": pinned_location,
    "pinned_location_exists": pinned_location_exists,
    "playback_engines": playback_engines,
    "linux64_playback_engine": linux64_playback_engine,
}
if editors_parse_error:
    editors["parse_error"] = editors_parse_error
elif editors_exit != 0:
    editors["stderr"] = stderr_of("editors")

# Display
display_exit = exit_of("display")
display = read_text("display.out").strip()
x11_socket = None
if display.startswith(":"):
    try:
        number = display[1:].split(".")[0]
        socket_path = f"/tmp/.X11-unix/X{number}"
        x11_socket = os.path.exists(socket_path) and os.stat(socket_path).st_mode & 0o170000 == 0o140000
    except (ValueError, OSError):
        x11_socket = False
display_check = {
    "command": "printenv DISPLAY",
    "exit": display_exit,
    "DISPLAY": display or None,
    "x11_socket": x11_socket,
    "ok": display_exit == 0 and bool(display),
}

# Disk (80 GiB free, informational in Phase 0)
df_exit = exit_of("df")
df_lines = read_text("df.out").splitlines()
available_bytes = None
if df_exit == 0 and len(df_lines) >= 2:
    fields = df_lines[1].split()
    if len(fields) >= 4:
        try:
            available_bytes = int(fields[3])
        except ValueError:
            available_bytes = None
required_bytes = 80 * 1024**3
df_human_lines = read_text("df_h.out").splitlines()
disk = {
    "command": "df -P -B1 .",
    "exit": df_exit,
    "available_bytes": available_bytes,
    "available_gib": round(available_bytes / 1024**3, 1) if available_bytes is not None else None,
    "required_gib": 80,
    "ok": available_bytes is not None and available_bytes >= required_bytes,
    "human": df_human_lines[1] if len(df_human_lines) >= 2 else None,
}

# Git
branch_exit = exit_of("branch")
head_exit = exit_of("head")
status_exit = exit_of("status")
branch = read_text("branch.out").strip() if branch_exit == 0 else None
head = read_text("head.out").strip() if head_exit == 0 else None
dirty = [line for line in read_text("status.out").splitlines() if line.strip()]
git_state = {
    "command": "git status --porcelain=v1",
    "branch": branch,
    "head": head,
    "dirty_count": len(dirty) if status_exit == 0 else None,
    "clean": (len(dirty) == 0) if status_exit == 0 else None,
    "dirty_files": [line[:200] for line in dirty[:20]],
    "ok": status_exit == 0,
}

fatal = []
warnings = []
if not cli["available"]:
    fatal.append("cli_missing")
elif not cli["ok"]:
    warnings.append("unity --version failed; CLI present but not healthy")
if not editors["ok"]:
    fatal.append("no_editor_entry")
if not editors["pinned_present"]:
    warnings.append(f"pinned Editor {editor_version} not listed by unity editors")
elif not editors["pinned_location_exists"]:
    warnings.append(f"pinned Editor {editor_version} has no existing binary location")
if editors["pinned_present"] and not editors["linux64_playback_engine"]:
    warnings.append("LinuxStandaloneSupport not found for the pinned Editor")
if not display_check["ok"]:
    fatal.append("no_display")
if not auth["ok"]:
    warnings.append("auth not logged in; Phase 1 may hit a sign-in prompt")
elif auth["sessionState"] == "stale":
    warnings.append("auth session is stale; CLI may require re-auth before Phase 1")
if not disk["ok"]:
    warnings.append("less than 80 GiB free or disk unreadable")
if git_state["dirty_count"] is not None and not git_state["clean"]:
    warnings.append(f"git tree is dirty ({git_state['dirty_count']} entries); expected before the initial commit")

document = {
    "phase": 0,
    "generated_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "repo": repo_root,
    "timebox_seconds": 180,
    "status": "fail" if fatal else "ok",
    "fatal": fatal,
    "warnings": warnings,
    "checks": {
        "cli": cli,
        "auth": auth,
        "editors": editors,
        "display": display_check,
        "disk": disk,
        "git": git_state,
    },
}
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")

if fatal:
    print(f"doctor: FAIL ({', '.join(fatal)}) -> {out}")
else:
    print(f"doctor: OK ({len(warnings)} warning(s)) -> {out}")
for warning in warnings:
    print(f"  warning: {warning}")
print(
    "  cli={} auth={} editors={} pinned={} display={} disk={}GiB git={}".format(
        cli["version"] or "missing",
        "logged-in" if auth["ok"] else "not-logged-in",
        editors["total"],
        "yes" if editors["pinned_present"] else "no",
        display_check["DISPLAY"] or "none",
        disk["available_gib"] if disk["available_gib"] is not None else "?",
        git_state["dirty_count"] if git_state["dirty_count"] is not None else "?",
    )
)
sys.exit(1 if fatal else 0)
PY
