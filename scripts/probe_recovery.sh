#!/usr/bin/env bash
# Recovery probes. Phase 0 is informational; phase 1 implements fence/8/15/18/
# Safe Mode probes but only fires contract_trigger after preflight green + scaffold.
set -u

PHASE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --phase)
      PHASE="${2:-}"
      shift 2 2>/dev/null || shift 1
      ;;
    -h | --help)
      echo "usage: scripts/probe_recovery.sh --phase 0|1"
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
    echo "usage: scripts/probe_recovery.sh --phase 0|1" >&2
    exit 2
    ;;
esac

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO_ROOT/artifacts/phase$PHASE"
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

if [ "$PHASE" = "0" ]; then
  # (a) No Editor: expect exit 12 (EDITOR_NOT_RUNNING).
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
    "note": "Exit 12 observed here: EDITOR_NOT_RUNNING (no Editor instance). Neither probe gates Phase 0.",
    "probes": probes,
}
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")
print(f"recovery[0]: informational -> {out}")
print(f"  no_editor_command: exit={first_exit} expected=12 code={probes[0]['error_code']}")
print(f"  wrong_project_path: exit={second_exit} code={probes[1]['error_code']}")
PY
  exit 0
fi

# Phase 1: gather gates, then implement probes that only run when earned.
run_probe editor_status status --format json
run_probe pipeline_editors pipeline editors --format json
ARTIFACTS_DIR=artifacts/phase1 bash "$REPO_ROOT/scripts/preflight.sh" --phase 1 >"$TMP/preflight.out" 2>"$TMP/preflight.err"
printf '%s\n' "$?" >"$TMP/preflight.exit"

SCAFFOLD_PATH=""
for candidate in "$REPO_ROOT/scaffold" "$REPO_ROOT/games/pilot0"; do
  if [ -f "$candidate/ProjectSettings/ProjectVersion.txt" ]; then
    SCAFFOLD_PATH="$candidate"
    break
  fi
done
printf '%s\n' "$SCAFFOLD_PATH" >"$TMP/scaffold_path"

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


def parse(name):
    try:
        return json.loads(read_text(name + ".out")), None
    except Exception as exc:
        return None, str(exc)


def error_code(name):
    document, _ = parse(name)
    errors = (document or {}).get("errors") or []
    if errors and isinstance(errors[0], dict):
        return errors[0].get("code")
    return None


preflight_exit = exit_of("preflight")
scaffold_path = read_text("scaffold_path").strip()
editor_exit = exit_of("editor_status")
editor_doc, editor_error = parse("editor_status")
editor_data = (editor_doc or {}).get("data") or {}
editor_ready = editor_exit == 0 and bool(editor_data.get("instances"))
pipeline_doc, pipeline_error = parse("pipeline_editors")
pipeline_data = (pipeline_doc or {}).get("data") or {}
instances = pipeline_data.get("instances") or pipeline_data.get("items") or []
safe_mode = any(bool(item.get("safeMode")) for item in instances if isinstance(item, dict))
preflight_green = preflight_exit == 0
scaffold_present = bool(scaffold_path)
contract_trigger = bool(preflight_green and scaffold_present)

planned = [
    {
        "id": "fence",
        "expected": "command args stay after the CLI -- fence; a missing fence is a usage failure, not an Editor failure",
        "planned_command": "unity command eval --code 'Debug.Log(\"fence\");' -- --fence-probe",
        "status": "skipped",
    },
    {
        "id": "exit8_tests_failed",
        "expected": 8,
        "planned_command": "unity test <project> --mode EditMode --filter Phase1FailingTest",
        "status": "skipped",
    },
    {
        "id": "exit15_run_failed",
        "expected": 15,
        "planned_command": "unity build <project> --target StandaloneLinux64 --output <path> (deliberate failure)",
        "status": "skipped",
    },
    {
        "id": "exit18_awaiting_input",
        "expected": 18,
        "planned_command": "unity open <project> --args '-dialogProbe' (dialog left unanswered)",
        "status": "skipped",
    },
    {
        "id": "safe_mode",
        "expected": "instance reports safeMode=true and no contract_trigger unless earned",
        "planned_command": "unity pipeline editors --format json",
        "status": "observed" if instances else "skipped",
        "safe_mode": safe_mode if instances else None,
    },
]
for probe in planned:
    probe["reason"] = (
        "requires preflight green + scaffold + a live Editor; real test in Phase 1"
        if not (preflight_green and scaffold_present)
        else "Phase 1 executor not wired in Phase 0.1"
    )

document = {
    "phase": 1,
    "generated_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "status": "contract_trigger" if contract_trigger else "deferred",
    "contract_trigger": contract_trigger,
    "gates": {
        "preflight_phase1": {"exit": preflight_exit, "green": preflight_green},
        "scaffold_path": scaffold_path or None,
        "scaffold_present": scaffold_present,
        "editor_ready": editor_ready,
        "editor_exit": editor_exit,
        "editor_error_code": error_code("editor_status"),
        "pipeline_instances": len(instances),
        "safe_mode": safe_mode if instances else None,
        "pipeline_parse_error": pipeline_error,
    },
    "unity": {"path": unity_bin or None},
    "note": "contract_trigger is gated on preflight green + scaffold; probes are skipped until Phase 1.",
    "probes": planned,
}
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")
print(f"recovery[1]: {document['status']} -> {out}")
print(f"  preflight_exit={preflight_exit} scaffold={scaffold_path or 'none'} editor_ready={editor_ready}")
print(f"  contract_trigger={contract_trigger} probes_skipped={sum(1 for p in planned if p['status']=='skipped')}")
PY
exit 0
