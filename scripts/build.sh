#!/usr/bin/env bash
# Batch-build the game for StandaloneLinux64, then wait for the build log marker
# and provenance instead of trusting the CLI return. Writes evidence/build/.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/gate_lib.sh
source "$REPO_ROOT/scripts/gate_lib.sh"

GAME_IN="${1:-}"
if [ -z "$GAME_IN" ]; then
  echo "GATE S11 FAIL: build needs a game path (scripts/build.sh games/<slug>)" >&2
  exit 1
fi
if [ ! -d "$GAME_IN" ]; then
  echo "GATE S11 FAIL: game path does not exist: $GAME_IN" >&2
  exit 1
fi

GAME="$(cd "$GAME_IN" && pwd)"
SLUG="$(game_slug "$GAME")"
if [ ! -f "$GAME/ProjectSettings/ProjectVersion.txt" ]; then
  echo "GATE S11 FAIL: $GAME is not a Unity project (missing ProjectSettings/ProjectVersion.txt)" >&2
  exit 1
fi

require_command S11 build unity || exit 1
require_editor_closed S11 "$GAME" || exit 1

TARGET="$(sed -n 's/^BUILD_TARGET=//p' "$REPO_ROOT/unity/versions.env")"
EDITOR_PIN="$(sed -n 's/^UNITY_EDITOR=//p' "$REPO_ROOT/unity/versions.env")"
if [ -z "$TARGET" ]; then
  TARGET="StandaloneLinux64"
fi

BUILD_DIR="$GAME/Builds"
ARTIFACT="$BUILD_DIR/$SLUG.x86_64"
EVIDENCE="$GAME/evidence/build"
LOG="$EVIDENCE/build.log"
RESPONSE="$EVIDENCE/build-response.json"
STDERR="$EVIDENCE/build-stderr.log"
PROVENANCE="$EVIDENCE/provenance.json"
BUILD_JSON="$EVIDENCE/build.json"
ARTIFACT_JSON="$EVIDENCE/artifact.json"

mkdir -p "$EVIDENCE"
rm -rf "$BUILD_DIR"
rm -f "$LOG" "$RESPONSE" "$STDERR" "$PROVENANCE" "$BUILD_JSON" "$ARTIFACT_JSON"
mkdir -p "$BUILD_DIR"
clean_editor_logs "$GAME"

STARTED_AT="$(utc_now)"
CLI_RC=0
set +e
unity build "$GAME" \
  --target "$TARGET" \
  --output "$ARTIFACT" \
  --log-file "$LOG" \
  --provenance-path "$PROVENANCE" \
  --format json \
  --no-banner \
  --no-tail \
  --non-interactive \
  --timeout 1800 \
  >"$RESPONSE" 2>"$STDERR"
CLI_RC=$?
set -e

# The CLI may return before the batch Editor has written its final marker.
# Poll the build log; a failed CLI call gets a shorter grace period.
WAIT_SECONDS=1800
if [ "$CLI_RC" -ne 0 ]; then
  WAIT_SECONDS=180
fi
DEADLINE=$((SECONDS + WAIT_SECONDS))
MARKER="timeout"
while [ "$SECONDS" -lt "$DEADLINE" ]; do
  if [ -f "$LOG" ] && grep -q "Build Finished, Result: Success" "$LOG"; then
    MARKER="success"
    break
  fi
  if [ -f "$LOG" ] && grep -q "Build Finished, Result: Failure" "$LOG"; then
    MARKER="failure"
    break
  fi
  sleep 5
done

# Provenance can land a moment after the marker.
PROV_DEADLINE=$((SECONDS + 60))
while [ ! -s "$PROVENANCE" ] && [ "$SECONDS" -lt "$PROV_DEADLINE" ]; do
  sleep 2
done

write_failure() {
  local reason="$1"
  python3 - "$BUILD_JSON" "$GAME" "$SLUG" "$TARGET" "$CLI_RC" "$MARKER" "$reason" "$STARTED_AT" <<'PY'
import json
import sys
from datetime import datetime, timezone

path, game, slug, target, cli_rc, marker, reason, started = sys.argv[1:9]
doc = {
    "schema": 1,
    "game": game,
    "slug": slug,
    "target": target,
    "status": "failed",
    "reason": reason,
    "cli_exit": int(cli_rc),
    "marker": marker,
    "started_at_utc": started,
    "ended_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "artifact": "Builds/%s.x86_64" % slug,
    "log": "evidence/build/build.log",
    "response": "evidence/build/build-response.json",
    "provenance": "evidence/build/provenance.json",
}
with open(path, "w", encoding="utf-8") as handle:
    json.dump(doc, handle, indent=2)
    handle.write("\n")
PY
}

if ! redact_or_fail S11 "$LOG" "$STDERR" "$RESPONSE"; then
  rm -f "$LOG" "$STDERR" "$RESPONSE"
  clean_editor_logs "$GAME"
  write_failure "redaction failed"
  exit 1
fi
local_source_logs=("$GAME/Logs/Editor.log" "$GAME/Logs/Editor-prev.log")
for source_log in "${local_source_logs[@]}"; do
  if [ -f "$source_log" ]; then
    if ! redact_or_fail S11 "$source_log"; then
      clean_editor_logs "$GAME"
      write_failure "source Editor log family redaction failed"
      exit 1
    fi
  fi
done
clean_editor_logs "$GAME"

if [ "$CLI_RC" -ne 0 ]; then
  write_failure "unity build exited $CLI_RC"
  echo "GATE S11 FAIL: unity build exited $CLI_RC (marker=$MARKER)" >&2
  exit 1
fi

if [ "$MARKER" != "success" ]; then
  write_failure "build log marker was '$MARKER'"
  echo "GATE S11 FAIL: build log did not report 'Build Finished, Result: Success' (marker=$MARKER)" >&2
  exit 1
fi

if [ ! -s "$PROVENANCE" ]; then
  write_failure "missing provenance"
  echo "GATE S11 FAIL: build provenance missing at $PROVENANCE" >&2
  exit 1
fi

if [ ! -x "$ARTIFACT" ]; then
  write_failure "missing executable artifact"
  echo "GATE S11 FAIL: build artifact missing or not executable: $ARTIFACT" >&2
  exit 1
fi

# Validate the provenance outcome, exit code, target, editor version, output,
# and source binding (vcs=git, revision=HEAD). source.dirty stays informational.
if ! python3 - "$PROVENANCE" "$TARGET" "$EDITOR_PIN" "$SLUG" "$REPO_ROOT" <<'PY'
import json
import subprocess
import sys

path, target, editor_pin, slug, repo_root = sys.argv[1:6]
try:
    doc = json.load(open(path, encoding="utf-8"))
except Exception as exc:
    raise SystemExit("GATE S11 FAIL: provenance is not valid JSON: %s" % exc)
try:
    head = subprocess.check_output(
        ["git", "-C", repo_root, "rev-parse", "HEAD"], text=True
    ).strip()
except Exception as exc:
    raise SystemExit("GATE S11 FAIL: cannot resolve git HEAD: %s" % exc)
problems = []
if doc.get("outcome") != "success":
    problems.append("outcome=%r" % doc.get("outcome"))
if doc.get("exitCode") != 0:
    problems.append("exitCode=%r" % doc.get("exitCode"))
build = doc.get("build") or {}
if build.get("target") != target:
    problems.append("target=%r" % build.get("target"))
editor = doc.get("editor") or {}
if editor_pin and editor.get("version") != editor_pin:
    problems.append("editor=%r" % editor.get("version"))
output = build.get("outputPath") or ""
if output.replace("\\", "/").split("/")[-1] != slug + ".x86_64":
    problems.append("outputPath=%r" % output)
source = doc.get("source") or {}
if source.get("vcs") != "git":
    problems.append("source.vcs=%r" % source.get("vcs"))
if source.get("revision") != head:
    problems.append("source.revision=%r (HEAD=%r)" % (source.get("revision"), head))
if problems:
    raise SystemExit("GATE S11 FAIL: provenance mismatch: " + ", ".join(problems))
PY
then
  write_failure "provenance validation failed"
  exit 1
fi

ARTIFACT_SHA="$(sha256sum "$ARTIFACT" | awk '{print $1}')"
ARTIFACT_SIZE="$(stat -c '%s' "$ARTIFACT")"
ARTIFACT_MODE="$(stat -c '%a' "$ARTIFACT")"
TREE_SHA="$(
  cd "$BUILD_DIR"
  find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}'
)"
FILE_COUNT="$(find "$BUILD_DIR" -type f | wc -l | tr -d ' ')"
ENDED_AT="$(utc_now)"

python3 - "$ARTIFACT_JSON" "$ARTIFACT" "$ARTIFACT_SHA" "$ARTIFACT_SIZE" "$ARTIFACT_MODE" "$TREE_SHA" "$FILE_COUNT" <<'PY'
import json
import sys

path, artifact, sha, size, mode, tree_sha, files = sys.argv[1:8]
doc = {
    "schema": 1,
    "path": artifact,
    "relative_path": "Builds/" + artifact.rsplit("/", 1)[-1],
    "sha256": sha,
    "size": int(size),
    "mode": mode,
    "executable": bool(int(mode, 8) & 0o111),
    "tree_sha256": tree_sha,
    "files": int(files),
}
with open(path, "w", encoding="utf-8") as handle:
    json.dump(doc, handle, indent=2)
    handle.write("\n")
PY

python3 - "$BUILD_JSON" "$GAME" "$SLUG" "$TARGET" "$CLI_RC" "$MARKER" "$STARTED_AT" "$ENDED_AT" "$ARTIFACT" "$ARTIFACT_SHA" "$ARTIFACT_SIZE" "$TREE_SHA" "$FILE_COUNT" "$PROVENANCE" "$REPO_ROOT" <<'PY'
import json
import subprocess
import sys

(path, game, slug, target, cli_rc, marker, started, ended,
 artifact, sha, size, tree_sha, files, provenance_path, repo_root) = sys.argv[1:16]
provenance = json.load(open(provenance_path, encoding="utf-8"))
try:
    git_revision = subprocess.check_output(
        ["git", "-C", repo_root, "rev-parse", "HEAD"], text=True
    ).strip()
except Exception as exc:
    raise SystemExit("GATE S11 FAIL: cannot resolve git HEAD for build.json: %s" % exc)
prov_revision = (provenance.get("source") or {}).get("revision")
if prov_revision != git_revision:
    raise SystemExit(
        "GATE S11 FAIL: build.json source_revision %r != provenance.source.revision %r"
        % (git_revision, prov_revision)
    )
doc = {
    "schema": 1,
    "game": game,
    "slug": slug,
    "target": target,
    "status": "success",
    "artifact": "Builds/%s.x86_64" % slug,
    "artifact_path": artifact,
    "artifact_sha256": sha,
    "artifact_size": int(size),
    "artifact_tree_sha256": tree_sha,
    "artifact_files": int(files),
    "cli_exit": int(cli_rc),
    "marker": "Build Finished, Result: Success",
    "provenance": {
        "outcome": provenance.get("outcome"),
        "exit_code": provenance.get("exitCode"),
        "target": (provenance.get("build") or {}).get("target"),
        "output_path": (provenance.get("build") or {}).get("outputPath"),
        "editor_version": (provenance.get("editor") or {}).get("version"),
        "editor_changeset": (provenance.get("editor") or {}).get("changeset"),
        "source_vcs": (provenance.get("source") or {}).get("vcs"),
        "source_revision": prov_revision,
        "source_dirty": (provenance.get("source") or {}).get("dirty"),
        "started_at": provenance.get("startedAt"),
        "ended_at": provenance.get("endedAt"),
    },
    "source_revision": prov_revision,
    "git_head": git_revision,
    "started_at_utc": started,
    "ended_at_utc": ended,
    "log": "evidence/build/build.log",
    "response": "evidence/build/build-response.json",
    "provenance_path": "evidence/build/provenance.json",
}
if doc["source_revision"] != doc["provenance"]["source_revision"]:
    raise SystemExit("GATE S11 FAIL: build.json source_revision does not equal provenance.source.revision")
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(doc, handle, indent=2)
    handle.write("\n")
PY

echo "build: OK target=$TARGET artifact=$ARTIFACT"
echo "build: sha256=$ARTIFACT_SHA tree_sha256=$TREE_SHA files=$FILE_COUNT"
