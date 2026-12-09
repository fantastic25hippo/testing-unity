#!/usr/bin/env bash
# Phase 0 recovery probes. Informational only: both probes are recorded and
# the script exits 0 after writing artifacts/phase0/recovery.json.
# Phase 1 extends this with fence/exit 8/15/18/Safe Mode probes.
set -u

PHASE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --phase)
      PHASE="${2:-}"
      shift 2 2>/dev/null || shift 1
      ;;
    -h | --help)
      echo "usage: scripts/probe_recovery.sh --phase 0"
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [ "$PHASE" != "0" ]; then
  echo "usage: scripts/probe_recovery.sh --phase 0 (phase '${PHASE:-none}' not implemented)" >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO_ROOT/artifacts/phase0"
OUT="$OUT_DIR/recovery.json"
mkdir -p "$OUT_DIR"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/unity-probe.XXXXXX")" || exit 0
trap 'rm -rf "$TMP"' EXIT

UNITY_BIN="$(command -v unity 2>/dev/null || true)"

run_probe() {
  local name="$1"
  shift
  if [ -n "$UNITY_BIN" ]; then
    timeout 30 "$UNITY_BIN" "$@" >"$TMP/$name.out" 2>"$TMP/$name.err"
    printf '%s\n' "$?" >"$TMP/$name.exit"
  else
    : >"$TMP/$name.out"
    printf 'unity CLI not found on PATH\n' >"$TMP/$name.err"
    printf '127\n' >"$TMP/$name.exit"
  fi
}

# (a) No Editor is running: expect exit 12 (EDITOR_UNREACHABLE).
run_probe no_editor_command command --format json
# (b) Wrong --project-path: record the exit code, no expected value in Phase 0.
run_probe wrong_project_path status --project-path /tmp/opencode/nonexistent --format json

python3 - "$TMP" "$OUT" "$UNITY_BIN" <<'PY'
import datetime
import json
import pathlib
import sys

tmp = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])
unity_bin = sys.argv[3]


def read_text(name):
    path = tmp / name
    return path.read_text(errors="replace") if path.exists() else ""


def exit_of(name):
    try:
        return int(read_text(name + ".exit").strip())
    except ValueError:
        return None


def excerpt(name, limit=1200):
    text = read_text(name).strip()
    return text[:limit] + ("..." if len(text) > limit else "")


def error_code(name):
    try:
        document = json.loads(read_text(name + ".out"))
    except Exception:
        return None
    errors = document.get("errors") or []
    if errors and isinstance(errors[0], dict):
        return errors[0].get("code")
    return None


probes = []
first_exit = exit_of("no_editor_command")
probes.append(
    {
        "id": "no_editor_command",
        "command": "unity command --format json",
        "exit": first_exit,
        "expected_exit": 12,
        "match": first_exit == 12,
        "status": "informational",
        "error_code": error_code("no_editor_command"),
        "stdout_excerpt": excerpt("no_editor_command.out"),
        "stderr_excerpt": excerpt("no_editor_command.err"),
    }
)

second_exit = exit_of("wrong_project_path")
probes.append(
    {
        "id": "wrong_project_path",
        "command": "unity status --project-path /tmp/opencode/nonexistent --format json",
        "exit": second_exit,
        "expected_exit": None,
        "match": None,
        "status": "informational",
        "error_code": error_code("wrong_project_path"),
        "stdout_excerpt": excerpt("wrong_project_path.out"),
        "stderr_excerpt": excerpt("wrong_project_path.err"),
        "note": (
            "Recorded only. With no Editor running, an existing and a nonexistent "
            "path return the same STATUS_NO_INSTANCES; re-probe with an Editor in Phase 1."
        ),
    }
)

document = {
    "phase": 0,
    "generated_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "status": "informational",
    "unity": {"path": unity_bin or None},
    "note": "Exit 12 is EDITOR_UNREACHABLE. Neither probe gates Phase 0; results are recorded for Phase 1.",
    "probes": probes,
}
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")

print(f"recovery: informational -> {out}")
print(f"  no_editor_command: exit={first_exit} expected=12 code={probes[0]['error_code']}")
print(f"  wrong_project_path: exit={second_exit} code={probes[1]['error_code']}")
PY

exit 0
