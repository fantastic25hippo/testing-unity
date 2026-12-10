#!/usr/bin/env bash
# Phase 2.2 gate: test -> build -> play -> smoke_player -> every checker.
# A failing phase prints "GATE <S-id> FAIL" and exits non-zero.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/gate_lib.sh
source "$REPO_ROOT/scripts/gate_lib.sh"

usage() {
  echo "usage: scripts/verify.sh --game games/<slug>" >&2
  exit "${1:-2}"
}

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
  usage 0
fi
if [ "${1:-}" != "--game" ] || [ -z "${2:-}" ]; then
  echo "GATE S1 FAIL: verify needs --game games/<slug>" >&2
  exit 1
fi

GAME_IN="$2"
if [ ! -d "$GAME_IN" ]; then
  echo "GATE S1 FAIL: game path does not exist: $GAME_IN" >&2
  exit 1
fi

GAME="$(cd "$GAME_IN" && pwd)"
SLUG="$(game_slug "$GAME")"
if [ ! -f "$GAME/ProjectSettings/ProjectVersion.txt" ]; then
  echo "GATE S1 FAIL: $GAME is not a Unity project (missing ProjectSettings/ProjectVersion.txt)" >&2
  exit 1
fi

# Stage-freeze commit for check_scope. Accept an explicit SCOPE_BASELINE,
# otherwise pin the current HEAD. Record the resolved SHA in verify-meta.json.
SCOPE_BASELINE="${SCOPE_BASELINE:-$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || true)}"
if [ -z "$SCOPE_BASELINE" ]; then
  echo "GATE S1 FAIL: cannot resolve SCOPE_BASELINE (set it to the stage-freeze commit)" >&2
  exit 1
fi
if ! SCOPE_SHA="$(git -C "$REPO_ROOT" rev-parse --verify "$SCOPE_BASELINE^{commit}" 2>/dev/null)"; then
  echo "GATE S1 FAIL: SCOPE_BASELINE is not a commit: $SCOPE_BASELINE" >&2
  exit 1
fi
export SCOPE_BASELINE SCOPE_SHA

SPEC_PATH="${SPEC:-$REPO_ROOT/specs/$SLUG.json}"
case "$SPEC_PATH" in
  /*) ;;
  *) SPEC_PATH="$REPO_ROOT/$SPEC_PATH" ;;
esac
if [ ! -f "$SPEC_PATH" ]; then
  SPEC_PATH="$GAME/spec.json"
fi
if [ ! -f "$SPEC_PATH" ]; then
  echo "GATE S1 FAIL: no spec for $SLUG (looked for specs/$SLUG.json and games/$SLUG/spec.json)" >&2
  exit 1
fi

EVIDENCE="$GAME/evidence"
mkdir -p "$EVIDENCE"
PHASES_TSV="$GAME/.verify-phases.tsv"
META="$EVIDENCE/verify-meta.json"
rm -f "$PHASES_TSV" "$META"
STARTED_AT="$(utc_now)"
FINAL_GATE=""
FINAL_NAME=""
FINALIZED=0

finalize() {
  local status="$1"
  python3 - "$META" "$GAME" "$SLUG" "$SPEC_PATH" "$STARTED_AT" "$status" "$FINAL_GATE" "$FINAL_NAME" "$PHASES_TSV" "$SCOPE_SHA" "$SCOPE_BASELINE" "$REPO_ROOT" <<'PY'
import json
import os
import subprocess
import sys
from datetime import datetime, timezone

(meta, game, slug, spec, started, status, failed_gate, failed_name,
 phases_path, scope_sha, scope_ref, repo_root) = sys.argv[1:13]

phases = []
if os.path.exists(phases_path):
    for raw in open(phases_path, encoding="utf-8"):
        line = raw.rstrip("\n")
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) != 6:
            continue
        gate, name, command, began, ended, rc = parts
        phases.append({
            "gate": gate,
            "name": name,
            "command": command,
            "started_at_utc": began,
            "ended_at_utc": ended,
            "exit": int(rc),
            "status": "passed" if int(rc) == 0 else "failed",
        })
try:
    revision = subprocess.check_output(
        ["git", "-C", repo_root, "rev-parse", "HEAD"], text=True
    ).strip()
except Exception:
    revision = None
doc = {
    "schema": 1,
    "game": game,
    "slug": slug,
    "spec": spec,
    "git_head": revision,
    "scope_baseline": scope_sha,
    "scope_baseline_ref": scope_ref,
    "started_at_utc": started,
    "finished_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "status": status,
    "complete": status not in ("in_progress", "running"),
    "failed_gate": failed_gate or None,
    "failed_phase": failed_name or None,
    "phases": phases,
}
with open(meta, "w", encoding="utf-8") as handle:
    json.dump(doc, handle, indent=2)
    handle.write("\n")
PY
}

on_exit() {
  local rc=$?
  if [ "$FINALIZED" -eq 0 ]; then
    FINAL_GATE="${FINAL_GATE:-S1}"
    FINAL_NAME="${FINAL_NAME:-verify}"
    finalize failed
  fi
  rm -f "$PHASES_TSV"
  exit "$rc"
}
trap on_exit EXIT

run_phase() {
  local gate="$1" name="$2"
  shift 2
  local began ended rc
  began="$(utc_now)"
  echo "verify: $name ..."
  if "$@"; then
    rc=0
  else
    rc=$?
  fi
  ended="$(utc_now)"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$gate" "$name" "$*" "$began" "$ended" "$rc" >>"$PHASES_TSV"
  if [ "$rc" -ne 0 ]; then
    FINAL_GATE="$gate"
    FINAL_NAME="$name"
    echo "GATE $gate FAIL: $name" >&2
    exit "$rc"
  fi
  echo "GATE $gate PASS: $name"
}

run_phase S1 test bash "$REPO_ROOT/scripts/test.sh" "$GAME"
run_phase S11 build bash "$REPO_ROOT/scripts/build.sh" "$GAME"
run_phase S3 play bash "$REPO_ROOT/scripts/play.sh" "$GAME"
run_phase S8 smoke_player bash "$REPO_ROOT/scripts/smoke_player.sh" "$GAME"

run_phase S1 check_trace python3 "$REPO_ROOT/scripts/check_trace.py" \
  --game "$GAME" \
  --spec "$SPEC_PATH" \
  --xml "$GAME/evidence/tests/playmode.xml" \
  --scaffold "$REPO_ROOT/scaffold"
run_phase S1 check_scope bash "$REPO_ROOT/scripts/check_scope.sh" --game "$GAME" --repo "$REPO_ROOT" --baseline "$SCOPE_SHA"
run_phase S1 check_docs bash "$REPO_ROOT/scripts/check_docs.sh"
run_phase S11 check_spec python3 "$REPO_ROOT/scripts/check_spec.py" --spec "$SPEC_PATH" --game "$GAME"
run_phase S11 check_quality python3 "$REPO_ROOT/scripts/check_quality.py" \
  --quality "$REPO_ROOT/unity/templates/quality.json" --spec "$SPEC_PATH"
run_phase S4 check_toolchain bash "$REPO_ROOT/scripts/check_toolchain.sh" "$GAME"

# check_evidence must read this run's meta, not a stale file from an earlier
# verify. Write the current in-progress document before invoking it.
finalize in_progress
run_phase S8 check_evidence python3 "$REPO_ROOT/scripts/check_evidence.py" \
  --game "$GAME" --spec "$SPEC_PATH" --evidence "$GAME/evidence"

finalize passed
FINALIZED=1
trap - EXIT
rm -f "$PHASES_TSV"
echo "verify: OK $GAME"
