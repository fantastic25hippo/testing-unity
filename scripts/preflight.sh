#!/usr/bin/env bash
# Phase 0.1 preflight. Phase 0 is the original readiness check; phase 1 is strict.
# Timebox: 3 minutes (20 s per CLI call, 8 calls max).
# Phase 0 fatal: no CLI, no Editor entry, no DISPLAY (exit 1).
# Phase 1 fatal: stale auth, inactive license, missing pinned Editor/Linux64,
# missing StandaloneLinux64, doctor check failure, unusable display, dirty tree,
# <80 GiB without a 1-2 Library cap, versions.env missing/mismatch, missing tools,
# non-loopback Pipeline. (exit 1)
set -u

PHASE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --phase)
      PHASE="${2:-}"
      shift 2 2>/dev/null || shift 1
      ;;
    -h | --help)
      echo "usage: scripts/preflight.sh [--phase 0|1]"
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done
case "$PHASE" in
  0 | 1) ;;
  *)
    echo "usage: scripts/preflight.sh [--phase 0|1]" >&2
    exit 2
    ;;
esac

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${ARTIFACTS_DIR:-artifacts/phase0}"
case "$ARTIFACTS_DIR" in
  /*) ;;
  *) ARTIFACTS_DIR="$REPO_ROOT/$ARTIFACTS_DIR" ;;
esac
OUT="$ARTIFACTS_DIR/doctor.json"
mkdir -p "$ARTIFACTS_DIR"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/unity-preflight.XXXXXX")" || {
  echo "preflight: mktemp failed" >&2
  exit 1
}
trap 'rm -rf "$TMP"' EXIT

CMD_TIMEOUT="${UNITY_PREFLIGHT_TIMEOUT:-20}"
VERSIONS_FILE="$REPO_ROOT/unity/versions.env"

read_version() {
  local key="$1"
  if [ -f "$VERSIONS_FILE" ]; then
    sed -n "s/^${key}=//p" "$VERSIONS_FILE" | head -n 1
  fi
}

UNITY_CLI_PIN="$(read_version UNITY_CLI)"
UNITY_EDITOR_PIN="$(read_version UNITY_EDITOR)"
BUILD_TARGET_PIN="$(read_version BUILD_TARGET)"
PACKAGES_LOCK_PIN="$(read_version PACKAGES_LOCK)"

if [ -f "$VERSIONS_FILE" ]; then
  printf '1\n' >"$TMP/versions_exists"
  wc -l <"$VERSIONS_FILE" | tr -d ' ' >"$TMP/versions_line_count"
else
  printf '0\n' >"$TMP/versions_exists"
  printf '0\n' >"$TMP/versions_line_count"
fi
printf '%s\n' "$UNITY_CLI_PIN" >"$TMP/cli_pin"
printf '%s\n' "$UNITY_EDITOR_PIN" >"$TMP/editor_pin"
printf '%s\n' "$BUILD_TARGET_PIN" >"$TMP/build_target_pin"
printf '%s\n' "$PACKAGES_LOCK_PIN" >"$TMP/packages_lock_pin"
printf '%s\n' "$VERSIONS_FILE" >"$TMP/versions_file"

# Scaffold lock pin is compared when the scaffold exists (Phase 2+).
SCAFFOLD_LOCK="$REPO_ROOT/scaffold/Packages/packages-lock.json"
if [ -f "$SCAFFOLD_LOCK" ]; then
  sha256sum "$SCAFFOLD_LOCK" >"$TMP/scaffold_lock_hash" 2>"$TMP/scaffold_lock_err" || true
else
  : >"$TMP/scaffold_lock_hash"
fi

CONCURRENCY_CAP="${UNITY_CONCURRENCY_CAP:-}"
if [ -z "$CONCURRENCY_CAP" ] && [ -f "$REPO_ROOT/unity/concurrency" ]; then
  CONCURRENCY_CAP="$(tr -d '[:space:]' <"$REPO_ROOT/unity/concurrency")"
fi
printf '%s\n' "$CONCURRENCY_CAP" >"$TMP/concurrency_cap"
printf '%s\n' "$REPO_ROOT" >"$TMP/repo_root"
printf '%s\n' "$ARTIFACTS_DIR" >"$TMP/artifacts_dir"
printf '%s\n' "$PHASE" >"$TMP/phase"
printf '%s\n' "$CMD_TIMEOUT" >"$TMP/cmd_timeout"

UNITY_BIN="$(command -v unity 2>/dev/null || true)"
printf '%s\n' "$UNITY_BIN" >"$TMP/unity_path"

# Required tools for phase 1 strict mode.
: >"$TMP/tools.tsv"
for tool in python3 sha256sum tar timeout ffmpeg ss xdpyinfo git; do
  path="$(command -v "$tool" 2>/dev/null || true)"
  printf '%s\t%s\n' "$tool" "$path" >>"$TMP/tools.tsv"
done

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
run_cli license license status --format json
run_cli editors editors --format json
run_cli doctor_cmd doctor --format json
run_cli build_targets build --list-targets --format json
if [ -n "$UNITY_EDITOR_PIN" ]; then
  run_cli modules modules "$UNITY_EDITOR_PIN" --format json
else
  : >"$TMP/modules.out"
  printf 'no UNITY_EDITOR in unity/versions.env\n' >"$TMP/modules.err"
  printf '127\n' >"$TMP/modules.exit"
fi
run_cli pipeline_editors pipeline editors --format json

# DISPLAY and a real display query (xdpyinfo).
if printenv DISPLAY >"$TMP/display.out" 2>"$TMP/display.err"; then
  printf '0\n' >"$TMP/display.exit"
  DISPLAY_VALUE="$(cat "$TMP/display.out")"
  if [ -n "$DISPLAY_VALUE" ] && command -v xdpyinfo >/dev/null 2>&1; then
    timeout 10 xdpyinfo -display "$DISPLAY_VALUE" >"$TMP/xdpyinfo.out" 2>"$TMP/xdpyinfo.err"
    printf '%s\n' "$?" >"$TMP/xdpyinfo.exit"
  else
    : >"$TMP/xdpyinfo.out"
    printf 'xdpyinfo unavailable or DISPLAY empty\n' >"$TMP/xdpyinfo.err"
    printf '127\n' >"$TMP/xdpyinfo.exit"
  fi
else
  printf '%s\n' "$?" >"$TMP/display.exit"
  : >"$TMP/xdpyinfo.out"
  printf 'DISPLAY unset\n' >"$TMP/xdpyinfo.err"
  printf '127\n' >"$TMP/xdpyinfo.exit"
fi

# Loopback listener inventory.
if command -v ss >/dev/null 2>&1; then
  timeout 10 ss -ltn >"$TMP/ss.out" 2>"$TMP/ss.err"
  printf '%s\n' "$?" >"$TMP/ss.exit"
else
  : >"$TMP/ss.out"
  printf 'ss unavailable\n' >"$TMP/ss.err"
  printf '127\n' >"$TMP/ss.exit"
fi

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
# Generated games/ is expected after `make new`; it stays visible to check_scope.
if git -C "$REPO_ROOT" status --porcelain=v1 -- . ':(exclude)games' >"$TMP/status.out" 2>"$TMP/status.err"; then
  printf '0\n' >"$TMP/status.exit"
else
  printf '%s\n' "$?" >"$TMP/status.exit"
fi

python3 - "$TMP" "$OUT" <<'PY'
import datetime
import json
import os
import pathlib
import re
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
    try:
        return int(read_text(name + ".exit").strip())
    except ValueError:
        return None


def stderr_of(name, limit=800):
    return read_text(name + ".err").strip()[:limit]


def truncate(value, limit=800):
    if isinstance(value, str) and len(value) > limit:
        return value[:limit] + "..."
    return value


phase = int(read_text("phase").strip() or "0")
repo_root = read_text("repo_root").strip()
artifacts_dir = read_text("artifacts_dir").strip()
cmd_timeout = read_text("cmd_timeout").strip()
unity_bin = read_text("unity_path").strip()
versions_file = read_text("versions_file").strip()
versions_exists = read_text("versions_exists").strip() == "1"
versions_line_count_raw = read_text("versions_line_count").strip()
try:
    versions_line_count = int(versions_line_count_raw)
except ValueError:
    versions_line_count = None
cli_pin = read_text("cli_pin").strip()
editor_pin = read_text("editor_pin").strip()
build_target_pin = read_text("build_target_pin").strip()
packages_lock_pin = read_text("packages_lock_pin").strip()
scaffold_lock_fields = read_text("scaffold_lock_hash").strip().split()
scaffold_lock_hash = scaffold_lock_fields[0] if scaffold_lock_fields else None
scaffold_lock_exists = os.path.isfile(
    os.path.join(repo_root, "scaffold", "Packages", "packages-lock.json")
)
concurrency_cap_raw = read_text("concurrency_cap").strip()
try:
    concurrency_cap = int(concurrency_cap_raw) if concurrency_cap_raw else None
except ValueError:
    concurrency_cap = None

# Tools
tools = {}
for line in read_text("tools.tsv").splitlines():
    if "\t" in line:
        name, path = line.split("\t", 1)
        tools[name] = path or None
missing_tools = [name for name, path in tools.items() if not path]
if not unity_bin:
    missing_tools.insert(0, "unity")

# CLI
version_exit = exit_of("version")
version = read_text("version.out").strip()
cli = {
    "command": "unity --version",
    "binary": unity_bin or None,
    "available": bool(unity_bin),
    "exit": version_exit,
    "version": truncate(version) or None,
    "ok": bool(unity_bin) and version_exit == 0 and bool(version),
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
    "strict_ok": bool(
        auth_exit == 0
        and auth_data.get("loggedIn")
        and auth_data.get("sessionState")
        and auth_data.get("sessionState") != "stale"
    ),
}
if auth_parse_error:
    auth["parse_error"] = auth_parse_error
elif auth_exit != 0:
    auth["stderr"] = stderr_of("auth")

# License
license_exit = exit_of("license")
license_doc, license_parse_error = read_json("license.out")
license_data = (license_doc or {}).get("data") or {}
license_check = {
    "command": "unity license status --format json",
    "exit": license_exit,
    "active": license_data.get("active"),
    "signedIn": license_data.get("signedIn"),
    "products": [
        item.get("product") for item in license_data.get("licenses") or [] if isinstance(item, dict)
    ],
    "ok": bool(license_exit == 0 and license_data.get("active") is True),
}
if license_parse_error:
    license_check["parse_error"] = license_parse_error
elif license_exit != 0:
    license_check["stderr"] = stderr_of("license")

# Editors / Linux support
editors_exit = exit_of("editors")
editors_doc, editors_parse_error = read_json("editors.out")
editors_data = (editors_doc or {}).get("data") or {}
items = editors_data.get("items") or []
reported_total = editors_data.get("total")
total = reported_total if isinstance(reported_total, int) else len(items)
pinned = None
for item in items:
    if editor_pin and str(item.get("version")) == editor_pin:
        pinned = item
        break
pinned_location = (pinned or {}).get("location")
pinned_location_exists = bool(pinned_location) and os.path.isfile(pinned_location)
playback_engines = None
linux64_support = False
if pinned_location:
    playback_engines = str(pathlib.Path(pinned_location).parent / "Data" / "PlaybackEngines")
    linux64_support = os.path.isdir(os.path.join(playback_engines, "LinuxStandaloneSupport"))
editors = {
    "command": "unity editors --format json",
    "exit": editors_exit,
    "ok": total > 0,
    "total": total,
    "versions": [str(item.get("version")) for item in items if item.get("version")],
    "pinned": editor_pin or None,
    "pinned_present": pinned is not None,
    "pinned_location": pinned_location,
    "pinned_location_exists": pinned_location_exists,
    "playback_engines": playback_engines,
    "linux64_support": linux64_support,
    "strict_ok": bool(pinned is not None and pinned_location_exists and linux64_support),
}
if editors_parse_error:
    editors["parse_error"] = editors_parse_error
elif editors_exit != 0:
    editors["stderr"] = stderr_of("editors")

# Modules (informational; Linux IL2CPP is not required for Mono StandaloneLinux64)
modules_exit = exit_of("modules")
modules_doc, modules_parse_error = read_json("modules.out")
modules_data = (modules_doc or {}).get("data") or {}
module_items = modules_data.get("items") or []
linux_modules = {}
for item in module_items:
    if isinstance(item, dict) and "linux" in str(item.get("id", "")).lower():
        linux_modules[str(item.get("id"))] = {
            "name": item.get("name"),
            "installed": item.get("isInstalled"),
            "status": item.get("status"),
        }
modules = {
    "command": f"unity modules {editor_pin} --format json" if editor_pin else None,
    "exit": modules_exit,
    "total": len(module_items),
    "linux": linux_modules,
    "ok": modules_exit == 0,
}
if modules_parse_error:
    modules["parse_error"] = modules_parse_error
elif modules_exit != 0:
    modules["stderr"] = stderr_of("modules")

# Build targets (StandaloneLinux64)
build_exit = exit_of("build_targets")
build_doc, build_parse_error = read_json("build_targets.out")
build_data = (build_doc or {}).get("data") or {}
target_items = build_data.get("items") or []
targets = [str(item.get("target")) for item in target_items if isinstance(item, dict)]
linux64_target = "StandaloneLinux64"
build_targets = {
    "command": "unity build --list-targets --format json",
    "exit": build_exit,
    "total": build_data.get("total"),
    "targets": targets,
    "linux64_target_present": linux64_target in targets,
    "pinned_target_present": bool(build_target_pin) and build_target_pin in targets,
    "ok": bool(build_exit == 0 and linux64_target in targets),
}
if build_parse_error:
    build_targets["parse_error"] = build_parse_error
elif build_exit != 0:
    build_targets["stderr"] = stderr_of("build_targets")
if build_target_pin != linux64_target:
    build_targets["pinned_target"] = build_target_pin or None

# unity doctor checks
doctor_exit = exit_of("doctor_cmd")
doctor_doc, doctor_parse_error = read_json("doctor_cmd.out")
doctor_data = (doctor_doc or {}).get("data") or {}
doctor_checks = doctor_data.get("checks") or []
doctor_statuses = {
    str(item.get("id")): item.get("status")
    for item in doctor_checks
    if isinstance(item, dict)
}
doctor_failures = [name for name, status in doctor_statuses.items() if status == "fail"]
doctor = {
    "command": "unity doctor --format json",
    "exit": doctor_exit,
    "statuses": doctor_statuses,
    "fail_checks": doctor_failures,
    "ok": bool(doctor_exit == 0 and not doctor_failures),
}
if doctor_parse_error:
    doctor["parse_error"] = doctor_parse_error
elif doctor_exit != 0:
    doctor["stderr"] = stderr_of("doctor_cmd")

# Display
display_exit = exit_of("display")
display = read_text("display.out").strip()
xdpyinfo_exit = exit_of("xdpyinfo")
xdpyinfo_text = read_text("xdpyinfo.out").strip().splitlines()
x11_socket = None
if display.startswith(":"):
    try:
        number = display[1:].split(".")[0]
        socket_path = f"/tmp/.X11-unix/X{number}"
        x11_socket = os.path.exists(socket_path) and os.stat(socket_path).st_mode & 0o170000 == 0o140000
    except (ValueError, OSError):
        x11_socket = False
display_check = {
    "command": "printenv DISPLAY; xdpyinfo -display $DISPLAY",
    "exit": display_exit,
    "DISPLAY": display or None,
    "x11_socket": x11_socket,
    "xdpyinfo_exit": xdpyinfo_exit,
    "xdpyinfo": truncate(xdpyinfo_text[0]) if xdpyinfo_text else None,
    "ok": display_exit == 0 and bool(display),
    "strict_ok": display_exit == 0 and bool(display) and xdpyinfo_exit == 0,
}

# Disk: 80 GiB or a 1-2 Library cap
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
cap_ok = concurrency_cap is not None and 1 <= concurrency_cap <= 2
disk = {
    "command": "df -P -B1 .",
    "exit": df_exit,
    "available_bytes": available_bytes,
    "available_gib": round(available_bytes / 1024**3, 1) if available_bytes is not None else None,
    "required_gib": 80,
    "concurrency_cap": concurrency_cap,
    "cap_ok": cap_ok,
    "ok": bool((available_bytes is not None and available_bytes >= required_bytes) or cap_ok),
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
    "ok": status_exit == 0 and len(dirty) == 0,
}

# Pipeline loopback verification
pipe_exit = exit_of("pipeline_editors")
pipe_doc, pipe_parse_error = read_json("pipeline_editors.out")
pipe_data = (pipe_doc or {}).get("data") or {}
instances = pipe_data.get("instances") or pipe_data.get("items") or []
pipeline_ports = []
for instance in instances:
    if not isinstance(instance, dict):
        continue
    for key in ("port", "pipelinePort", "serverPort"):
        value = instance.get(key)
        if isinstance(value, int):
            pipeline_ports.append(value)
    server = instance.get("pipelineServer")
    if isinstance(server, dict):
        value = server.get("port")
        if isinstance(value, int):
            pipeline_ports.append(value)
        for endpoint in server.get("endpoints") or []:
            if isinstance(endpoint, dict) and isinstance(endpoint.get("port"), int):
                pipeline_ports.append(endpoint["port"])
pipeline_ports = sorted(set(pipeline_ports))

ss_exit = exit_of("ss")
ss_lines = read_text("ss.out").splitlines()
listeners = []
for line in ss_lines[1:]:
    fields = line.split()
    if len(fields) < 4:
        continue
    state, local = fields[0], fields[3]
    if state != "LISTEN" or ":" not in local:
        continue
    address, port_raw = local.rsplit(":", 1)
    address = address.split("%", 1)[0]
    try:
        port = int(port_raw)
    except ValueError:
        continue
    normalized = address.strip("[]")
    loopback = normalized == "::1" or normalized == "127.0.0.1" or normalized.startswith("127.")
    listeners.append({"address": address, "port": port, "loopback": loopback})
listeners_by_port = {}
for listener in listeners:
    listeners_by_port.setdefault(listener["port"], []).append(listener)

unverified_ports = [port for port in pipeline_ports if port not in listeners_by_port]
non_loopback_ports = sorted(
    {
        port
        for port in pipeline_ports
        for listener in listeners_by_port.get(port, [])
        if not listener["loopback"]
    }
)
non_loopback_listeners = sorted(
    {f"{item['address']}:{item['port']}" for item in listeners if not item["loopback"]}
)
if pipe_exit != 0:
    pipeline_verified = False
elif not instances:
    pipeline_verified = ss_exit == 0
elif not pipeline_ports or unverified_ports:
    pipeline_verified = False
else:
    pipeline_verified = True
# Fail only on a Pipeline port bound off loopback. Unverified inventory and
# non-Pipeline listeners are warnings, not strict failures.
pipeline_ok = not non_loopback_ports
pipeline = {
    "command": "unity pipeline editors --format json; ss -ltn",
    "exit": pipe_exit,
    "instances": len(instances),
    "ports": pipeline_ports,
    "ss_exit": ss_exit,
    "verified": pipeline_verified,
    "unverified_ports": unverified_ports,
    "non_loopback_ports": non_loopback_ports,
    "non_loopback_listeners": non_loopback_listeners,
    "ok": pipeline_ok,
}
if pipe_parse_error:
    pipeline["parse_error"] = pipe_parse_error
elif pipe_exit != 0:
    pipeline["stderr"] = stderr_of("pipeline_editors")

# versions.env
versions_data = {}
if versions_exists:
    version_lines = pathlib.Path(versions_file).read_text().splitlines()
    for line in version_lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if "=" in line:
            key, value = line.split("=", 1)
            versions_data[key.strip()] = value.strip()
expected_keys = {"UNITY_CLI", "UNITY_EDITOR", "BUILD_TARGET", "PACKAGES_LOCK"}
packages_lock_is_sha = bool(re.fullmatch(r"[0-9a-f]{64}", packages_lock_pin or ""))
packages_lock_pending = packages_lock_pin == "pending-phase1"
cli_version_match = bool(cli["version"] and cli_pin and cli["version"] == cli_pin)
build_target_match = bool(build_target_pin == linux64_target and build_targets["pinned_target_present"])
editor_pin_match = bool(editor_pin and editors["pinned_present"] and editors["pinned_location_exists"])
packages_lock_match = bool(
    not scaffold_lock_exists or (scaffold_lock_hash and packages_lock_pin == scaffold_lock_hash)
)
versions = {
    "file": versions_file,
    "exists": versions_exists,
    "line_count": versions_line_count,
    "values": versions_data,
    "complete": bool(
        versions_exists
        and set(versions_data) == expected_keys
        and all(versions_data.get(key) for key in expected_keys)
        and versions_line_count == 4
    ),
    "cli_pin": cli_pin or None,
    "editor_pin": editor_pin or None,
    "build_target_pin": build_target_pin or None,
    "packages_lock": packages_lock_pin or None,
    "packages_lock_is_sha256": packages_lock_is_sha,
    "packages_lock_pending": packages_lock_pending,
    "scaffold_lock_exists": scaffold_lock_exists,
    "scaffold_lock_hash": scaffold_lock_hash,
    "packages_lock_match": packages_lock_match,
    "cli_version_match": cli_version_match,
    "editor_pin_match": editor_pin_match,
    "build_target_match": build_target_match,
    "match": bool(cli_version_match and editor_pin_match and build_target_match and packages_lock_match),
}
if not versions_exists:
    versions["error"] = "missing unity/versions.env"
elif not versions["complete"]:
    versions["error"] = "expected exactly 4 key=value lines: UNITY_CLI, UNITY_EDITOR, BUILD_TARGET, PACKAGES_LOCK"

fatal = []
warnings = []

# Phase 0 fatal set is intentionally narrow.
if not cli["available"]:
    fatal.append("cli_missing")
if editors["total"] == 0:
    fatal.append("no_editor_entry")
if not display_check["ok"]:
    fatal.append("no_display")

if not cli["ok"] and cli["available"]:
    warnings.append("unity --version failed; CLI present but not healthy")
if not auth["ok"]:
    warnings.append("auth not logged in; Phase 1 may hit a sign-in prompt")
elif not auth["strict_ok"]:
    warnings.append("auth session is stale; re-auth before Phase 1")
if not license_check["ok"]:
    warnings.append("Unity license is not active")
if not editors["pinned_present"]:
    warnings.append(f"pinned Editor {editor_pin or '(missing)'} not listed by unity editors")
elif not editors["pinned_location_exists"]:
    warnings.append(f"pinned Editor {editor_pin} has no existing binary location")
elif not linux64_support:
    warnings.append("LinuxStandaloneSupport not found for the pinned Editor")
if not build_targets["ok"]:
    warnings.append("StandaloneLinux64 is not listed by unity build --list-targets")
if not doctor["ok"]:
    warnings.append("unity doctor reported a failed check")
if not display_check["strict_ok"]:
    warnings.append("xdpyinfo did not prove a usable display")
if not disk["ok"]:
    warnings.append("less than 80 GiB free and no 1-2 Library concurrency cap")
if not git_state["ok"]:
    warnings.append(f"git tree is dirty ({git_state['dirty_count']} entries)")
if not versions["exists"]:
    warnings.append("unity/versions.env is missing")
elif not versions["complete"]:
    warnings.append("unity/versions.env is incomplete or has extra lines")
elif not versions["match"]:
    warnings.append("unity/versions.env does not match CLI/Editor/target")
if versions["packages_lock_pending"]:
    warnings.append("PACKAGES_LOCK=pending-phase1; pin it before Phase 1")
if missing_tools:
    warnings.append(f"missing tools: {', '.join(missing_tools)}")
if not pipeline["ok"]:
    warnings.append("Pipeline port is bound off loopback: " + ", ".join(str(p) for p in pipeline["non_loopback_ports"]))
elif not pipeline["verified"]:
    warnings.append("Pipeline listener inventory is unverified; not fatal in phase 1")
if pipeline["non_loopback_listeners"]:
    warnings.append("non-Pipeline listeners off loopback: " + ", ".join(pipeline["non_loopback_listeners"][:8]))

# Phase 1 strict fatal set.
if phase == 1:
    strict = []
    if not cli["available"]:
        strict.append("cli_missing")
    elif not cli["ok"]:
        strict.append("cli_unhealthy")
    if not auth["strict_ok"]:
        strict.append("auth_session_stale")
    if not license_check["ok"]:
        strict.append("license_inactive")
    if not editors["strict_ok"]:
        strict.append("pinned_editor_missing")
    if not linux64_support:
        strict.append("linux64_support_missing")
    if not build_targets["ok"]:
        strict.append("standalone_linux64_target_missing")
    if not doctor["ok"]:
        strict.append("doctor_check_failed")
    if not display_check["strict_ok"]:
        strict.append("display_unusable")
    if not git_state["ok"]:
        strict.append("git_dirty")
    if not disk["ok"]:
        strict.append("disk_low")
    if not versions["exists"]:
        strict.append("versions_missing")
    elif not versions["complete"]:
        strict.append("versions_incomplete")
    elif not versions["match"]:
        strict.append("versions_mismatch")
    if versions["packages_lock_pending"] or (versions["exists"] and not versions["packages_lock_is_sha256"]):
        strict.append("versions_packages_lock_unpinned")
    if scaffold_lock_exists and not packages_lock_match:
        strict.append("versions_packages_lock_mismatch")
    if missing_tools:
        strict.append("tools_missing")
    if not pipeline["ok"]:
        strict.append("pipeline_non_loopback")
    fatal = sorted(set(strict))

document = {
    "phase": phase,
    "strict": phase == 1,
    "generated_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "repo": repo_root,
    "artifacts_dir": artifacts_dir,
    "timebox_seconds": 180,
    "command_timeout_seconds": int(cmd_timeout) if cmd_timeout.isdigit() else None,
    "status": "fail" if fatal else "ok",
    "fatal": fatal,
    "warnings": warnings,
    "checks": {
        "tools": {"required": sorted(tools.keys()), "items": tools, "missing": missing_tools, "ok": not missing_tools},
        "versions": versions,
        "cli": cli,
        "auth": auth,
        "license": license_check,
        "editors": editors,
        "linux64": {
            "playback_engines": playback_engines,
            "support_dir": os.path.join(playback_engines, "LinuxStandaloneSupport") if playback_engines else None,
            "present": linux64_support,
            "ok": linux64_support,
        },
        "build_targets": build_targets,
        "modules": modules,
        "doctor": doctor,
        "display": display_check,
        "disk": disk,
        "git": git_state,
        "pipeline_loopback": pipeline,
    },
}
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")

if fatal:
    print(f"doctor[{phase}]: FAIL ({', '.join(fatal)}) -> {out}")
else:
    print(f"doctor[{phase}]: OK ({len(warnings)} warning(s)) -> {out}")
for warning in warnings:
    print(f"  warning: {warning}")
print(
    "  cli={} auth={}({}) license={} editors={} pinned={} linux64={} display={}(xdpyinfo={}) disk={}GiB git={} versions={} tools={} pipeline={}".format(
        cli["version"] or "missing",
        "logged-in" if auth["ok"] else "not-logged-in",
        auth["sessionState"] or "?",
        "active" if license_check["ok"] else "inactive",
        editors["total"],
        "yes" if editors["pinned_present"] else "no",
        "yes" if linux64_support else "no",
        display_check["DISPLAY"] or "none",
        display_check["xdpyinfo_exit"],
        disk["available_gib"] if disk["available_gib"] is not None else "?",
        git_state["dirty_count"] if git_state["dirty_count"] is not None else "?",
        "ok" if versions["complete"] and versions["match"] else "mismatch",
        "ok" if not missing_tools else "missing",
        "ok" if pipeline["ok"] else "fail",
    )
)
sys.exit(1 if fatal else 0)
PY
