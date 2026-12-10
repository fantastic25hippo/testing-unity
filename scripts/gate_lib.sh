#!/usr/bin/env bash
# Shared helpers for the Phase 2.2 gate scripts.
# Sourced, never executed directly.

gate_lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$gate_lib_dir/.." && pwd)}"

# Replace -accessToken / -hubSessionId values (inline or on the following
# non-empty line) and JSON-ish accessToken/hubSessionId assignments. Values are
# never printed. A flag stays armed across blank lines and adjacent flag lines;
# the first following non-empty, non-flag line is the value and is redacted.
# Returns non-zero if the file cannot be rewritten or a residual token remains.
redact_file() {
  local file="${1:-}"
  [ -n "$file" ] && [ -f "$file" ] || return 0
  python3 - "$file" <<'PY'
import os
import re
import sys

path = sys.argv[1]
try:
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        text = handle.read()
except OSError as exc:
    print("redact: cannot read %s: %s" % (path, exc), file=sys.stderr)
    raise SystemExit(1)

REDACTED = "[REDACTED]"
FLAGS = r"(?:accessToken|access-token|hubSessionId|hub-session-id)"
flag_line_re = re.compile(r"^-{1,2}" + FLAGS + r"$")
inline_re = re.compile(r"(-{1,2}" + FLAGS + r")(\s*[= ]\s*)([^\s\"']+)")
json_re = re.compile(
    r"((?:\"(?:accessToken|access-token|hubSessionId|hub-session-id)\"|"
    r"accessToken|access-token|hubSessionId|hub-session-id)\s*[:=]\s*)"
    r"\"[^\"]*\""
)
bare_re = re.compile(
    r"((?:accessToken|access-token|hubSessionId|hub-session-id)\s*[:=]\s*)"
    r"[^\s\"',;}]+"
)
license_re = re.compile(
    r"(Successfully updated the access token)(\s+)([^\s\"']+)"
)


def scrub_line(line):
    line = inline_re.sub(r"\1\2" + REDACTED, line)
    line = json_re.sub(r'\1"' + REDACTED + '"', line)
    line = bare_re.sub(r"\1" + REDACTED, line)
    line = license_re.sub(r"\1 " + REDACTED, line)
    return line


lines = text.splitlines()
out = []
armed = False
for line in lines:
    stripped = line.strip()
    if armed:
        if stripped == "" or flag_line_re.match(stripped):
            out.append(line)
            continue
        out.append(REDACTED)
        armed = False
        continue
    if flag_line_re.match(stripped):
        out.append(line)
        armed = True
        continue
    out.append(scrub_line(line))

new_text = "\n".join(out)
if text.endswith("\n"):
    new_text += "\n"


def residual_problems(values):
    problems = []
    for index, line in enumerate(values, 1):
        stripped = line.strip()
        if flag_line_re.match(stripped):
            j = index
            while j < len(values) and values[j].strip() == "":
                j += 1
            while j < len(values) and flag_line_re.match(values[j].strip()):
                j += 1
                while j < len(values) and values[j].strip() == "":
                    j += 1
            if j < len(values) and values[j].strip() != REDACTED:
                problems.append("%d: flag followed by a non-redacted value" % index)
        for match in inline_re.finditer(line):
            if match.group(3) != REDACTED:
                problems.append("%d: inline flag value is not redacted" % index)
        for match in json_re.finditer(line):
            if not match.group(0).endswith('"' + REDACTED + '"'):
                problems.append("%d: JSON flag value is not redacted" % index)
        for match in bare_re.finditer(line):
            if not match.group(0).endswith(REDACTED):
                problems.append("%d: assignment value is not redacted" % index)
        for match in license_re.finditer(line):
            if match.group(3) != REDACTED:
                problems.append("%d: access-token line value is not redacted" % index)
    return problems


problems = residual_problems(new_text.splitlines())
if problems:
    for problem in problems[:10]:
        print("redact: residual token at line " + problem, file=sys.stderr)
    raise SystemExit(1)

if new_text != text:
    try:
        mode = os.stat(path).st_mode
        temporary = path + ".redact.tmp"
        with open(temporary, "w", encoding="utf-8") as handle:
            handle.write(new_text)
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    except OSError as exc:
        try:
            os.unlink(path + ".redact.tmp")
        except OSError:
            pass
        print("redact: cannot rewrite %s: %s" % (path, exc), file=sys.stderr)
        raise SystemExit(1)
PY
}

# Fatal redaction wrapper: print a named gate and return non-zero if any file
# cannot be safely redacted. Never prints file contents.
redact_or_fail() {
  local gate="$1"
  shift
  local file
  for file in "$@"; do
    [ -n "$file" ] || continue
    [ -e "$file" ] || continue
    if ! redact_file "$file"; then
      echo "GATE $gate FAIL: redaction failed or residual token in $file" >&2
      return 1
    fi
  done
  return 0
}

# Delete the whole Editor log family, including the rotated Editor-prev.log.
clean_editor_logs() {
  local game="${1:-}"
  [ -n "$game" ] || return 0
  find "$game/Logs" -maxdepth 1 -type f -name 'Editor*.log' -delete 2>/dev/null || true
  return 0
}

# Failure path for an unsafe sibling (CLI/stderr) redaction: remove the
# siblings and the entire source Editor log family.
sibling_redaction_failure() {
  local cli="${1:-}" stderr="${2:-}" game="${3:-}"
  rm -f "$cli" "$stderr"
  clean_editor_logs "$game"
}

# Print the PIDs of Editor main processes whose command line references the
# given project path. Only the PID is printed; command lines may contain secrets.
editor_pids_for_project() {
  local game="$1"
  ps -eo pid=,args= 2>/dev/null | awk -v g="$game" '
    index($0, g) > 0 && ($0 ~ /\/Editor\/Unity( |$)/) { print $1 }
  ' | sort -u
}

pipeline_pids_for_project() {
  local game="$1"
  unity pipeline editors --format json 2>/dev/null | python3 -c '
import json, sys
game = sys.argv[1]
try:
    doc = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
for item in (doc.get("data") or {}).get("instances") or []:
    if item.get("isRunning") and item.get("projectPath") == game:
        pid = item.get("pid")
        if pid:
            print(pid)
' "$game" || true
}

# Fail a named gate when the game project already has an open Editor or lock.
require_editor_closed() {
  local gate="$1" game="$2"
  local pids lock="no"
  pids="$( { editor_pids_for_project "$game"; pipeline_pids_for_project "$game"; } | sort -u | tr '\n' ' ' | sed 's/  */ /g' )"
  if [ -e "$game/Temp/UnityLockfile" ]; then
    lock="yes"
  fi
  if [ -n "$pids" ] || [ "$lock" = "yes" ]; then
    echo "GATE $gate FAIL: Unity Editor is already open for $game (pids:${pids:- unknown}; lock:$lock)" >&2
    return 1
  fi
  return 0
}

# Print "total passed failed skipped result" for an NUnit XML report.
nunit_counts() {
  local xml="$1"
  python3 - "$xml" <<'PY'
import sys
import xml.etree.ElementTree as ET

try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    raise SystemExit("nunit: cannot parse %s: %s" % (sys.argv[1], exc))
total = int(root.get("total", "0") or 0)
passed = int(root.get("passed", "0") or 0)
failed = int(root.get("failed", "0") or 0)
skipped = int(root.get("skipped", "0") or 0)
print(total, passed, failed, skipped, root.get("result", "Unknown"))
PY
}

# Print one failed test name per line (name attribute).
nunit_failed_names() {
  local xml="$1"
  python3 - "$xml" <<'PY'
import sys
import xml.etree.ElementTree as ET

root = ET.parse(sys.argv[1]).getroot()
for case in root.iter("test-case"):
    if case.get("result") in ("Failed", "Error"):
        print(case.get("name") or case.get("fullname") or "?")
PY
}

utc_now() {
  date -u +%Y-%m-%dT%H:%M:%SZ
}

game_slug() {
  basename "$1"
}

# Check that a command exists on PATH; otherwise print a named gate failure.
require_command() {
  local gate="$1" name="$2" command="$3"
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "GATE $gate FAIL: missing command '$command' for $name" >&2
    return 1
  fi
  return 0
}
