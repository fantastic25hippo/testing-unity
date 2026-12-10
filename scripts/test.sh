#!/usr/bin/env bash
# Run a game's EditMode and PlayMode suites and keep the NUnit XML + redacted logs.
# Fails named S1 when an Editor already owns the project, an XML is missing/empty,
# zero tests run, redaction fails, or any test fails.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/gate_lib.sh
source "$REPO_ROOT/scripts/gate_lib.sh"

GAME_IN="${1:-}"
if [ -z "$GAME_IN" ]; then
  echo "GATE S1 FAIL: test needs a game path (scripts/test.sh games/<slug>)" >&2
  exit 1
fi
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

require_command S1 test unity || exit 1
require_editor_closed S1 "$GAME" || exit 1

EVIDENCE="$GAME/evidence/tests"
mkdir -p "$EVIDENCE" "$GAME/Logs"

EDIT_RC=0
PLAY_RC=0
EDIT_SUMMARY="missing"
PLAY_SUMMARY="missing"

# Copy the current Unity Editor log, then redact the evidence copy and the
# entire source Editor log family (Editor.log + Editor-prev.log). Any failure is
# fatal for the mode and removes the raw family.
safe_editor_log() {
  local log="$1"
  local source="$GAME/Logs/Editor.log"
  local source_prev="$GAME/Logs/Editor-prev.log"
  if [ -f "$source" ]; then
    cp "$source" "$log"
  else
    : >"$log"
  fi
  if ! redact_or_fail S1 "$log"; then
    rm -f "$log"
    clean_editor_logs "$GAME"
    return 1
  fi
  local candidate
  for candidate in "$source" "$source_prev"; do
    if [ -f "$candidate" ]; then
      if ! redact_or_fail S1 "$candidate"; then
        clean_editor_logs "$GAME"
        return 1
      fi
    fi
  done
  clean_editor_logs "$GAME"
  return 0
}

run_mode() {
  local mode="$1" lower="$2"
  local xml="$EVIDENCE/$lower.xml"
  local log="$EVIDENCE/$lower.log"
  local cli="$EVIDENCE/$lower-cli.json"
  local stderr="$EVIDENCE/$lower-stderr.log"
  local rc=0
  local summary=""
  local total=0 passed=0 failed=0 skipped=0 result="Unknown"
  local names=""

  echo "test: $mode (editor closed) ..."
  rm -f "$xml" "$log" "$cli" "$stderr"
  clean_editor_logs "$GAME"

  unity test "$GAME" \
    --mode "$mode" \
    -o "$xml" \
    --format json \
    --no-banner \
    --non-interactive \
    --timeout 1800 \
    >"$cli" 2>"$stderr"
  rc=$?

  if ! redact_or_fail S1 "$cli" "$stderr"; then
    sibling_redaction_failure "$cli" "$stderr" "$GAME"
    return 1
  fi
  if ! safe_editor_log "$log"; then
    sibling_redaction_failure "$cli" "$stderr" "$GAME"
    return 1
  fi

  if [ ! -s "$xml" ]; then
    echo "GATE S1 FAIL: $mode produced no NUnit XML at $xml" >&2
    return 1
  fi

  if ! summary="$(nunit_counts "$xml")"; then
    echo "GATE S1 FAIL: $mode produced an unreadable NUnit XML at $xml" >&2
    return 1
  fi
  read -r total passed failed skipped result <<<"$summary"
  if [ "$total" -eq 0 ]; then
    echo "GATE S1 FAIL: $mode ran zero tests" >&2
    return 1
  fi
  if [ "$result" != "Passed" ] || [ "$failed" -ne 0 ] || [ "$rc" -ne 0 ]; then
    if ! names="$(nunit_failed_names "$xml" | paste -sd ',' - | sed 's/,/, /g')"; then
      names=""
    fi
    echo "$mode: $passed/$total passed, $failed failed, $skipped skipped (result=$result, exit=$rc)"
    if [ -n "$names" ]; then
      echo "$mode failed: $names"
    fi
    return 1
  fi

  echo "$mode: $passed/$total passed (result=$result, exit=$rc)"
  return 0
}

if run_mode EditMode editmode; then
  EDIT_RC=0
else
  EDIT_RC=$?
fi
if [ -s "$EVIDENCE/editmode.xml" ]; then
  if ! EDIT_SUMMARY="$(nunit_counts "$EVIDENCE/editmode.xml")"; then
    EDIT_SUMMARY="unreadable"
  fi
fi

if run_mode PlayMode playmode; then
  PLAY_RC=0
else
  PLAY_RC=$?
fi
if [ -s "$EVIDENCE/playmode.xml" ]; then
  if ! PLAY_SUMMARY="$(nunit_counts "$EVIDENCE/playmode.xml")"; then
    PLAY_SUMMARY="unreadable"
  fi
fi

python3 - "$EVIDENCE/tests.json" "$GAME" "$SLUG" "$EDIT_RC" "$PLAY_RC" "$EDIT_SUMMARY" "$PLAY_SUMMARY" <<'PY'
import json
import sys
from datetime import datetime, timezone

path, game, slug, edit_rc, play_rc, edit_summary, play_summary = sys.argv[1:8]
now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
doc = {
    "schema": 1,
    "game": game,
    "slug": slug,
    "written_at_utc": now,
    "editmode": {
        "exit": int(edit_rc),
        "summary": edit_summary,
        "xml": "evidence/tests/editmode.xml",
        "log": "evidence/tests/editmode.log",
        "cli": "evidence/tests/editmode-cli.json",
    },
    "playmode": {
        "exit": int(play_rc),
        "summary": play_summary,
        "xml": "evidence/tests/playmode.xml",
        "log": "evidence/tests/playmode.log",
        "cli": "evidence/tests/playmode-cli.json",
    },
    "status": "passed" if int(edit_rc) == 0 and int(play_rc) == 0 else "failed",
}
with open(path, "w", encoding="utf-8") as handle:
    json.dump(doc, handle, indent=2)
    handle.write("\n")
PY

if [ "$EDIT_RC" -ne 0 ] || [ "$PLAY_RC" -ne 0 ]; then
  echo "GATE S1 FAIL: test failed (EditMode exit=$EDIT_RC, PlayMode exit=$PLAY_RC)" >&2
  exit 1
fi

echo "test: OK EditMode + PlayMode"
