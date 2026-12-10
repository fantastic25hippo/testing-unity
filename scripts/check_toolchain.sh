#!/usr/bin/env bash
# Toolchain gate: unity/versions.env must match the CLI, project editor version,
# package manifest, package lock, and the Input System-only project setting.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/gate_lib.sh
source "$REPO_ROOT/scripts/gate_lib.sh"

GAME_IN="${1:-}"
if [ -z "$GAME_IN" ]; then
  echo "GATE S4 FAIL: check_toolchain needs a game path (scripts/check_toolchain.sh games/<slug>)" >&2
  exit 1
fi
if [ ! -d "$GAME_IN" ]; then
  echo "GATE S4 FAIL: game path does not exist: $GAME_IN" >&2
  exit 1
fi

GAME="$(cd "$GAME_IN" && pwd)"
VERSIONS="$REPO_ROOT/unity/versions.env"
[ -f "$VERSIONS" ] || { echo "GATE S4 FAIL: missing $VERSIONS" >&2; exit 1; }

CLI_VERSION="$(unity --version 2>/dev/null | tr -d '\r' | tail -n 1 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
if [ -z "$CLI_VERSION" ]; then
  echo "GATE S4 FAIL: unity --version produced no version" >&2
  exit 1
fi

python3 - "$GAME" "$VERSIONS" "$CLI_VERSION" <<'PY'
import hashlib
import json
import os
import re
import sys

game, versions_path, cli_version = sys.argv[1:4]


def fail(message):
    print("GATE S4 FAIL: check_toolchain: " + message, file=sys.stderr)
    raise SystemExit(1)


values = {}
lines = []
for raw in open(versions_path, encoding="utf-8"):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    lines.append(line)
    if "=" not in line:
        fail("invalid versions line: " + line)
    key, value = line.split("=", 1)
    values[key.strip()] = value.strip()

expected_keys = {"UNITY_CLI", "UNITY_EDITOR", "BUILD_TARGET", "PACKAGES_LOCK"}
if len(lines) != 4 or set(values) != expected_keys:
    fail("unity/versions.env must contain exactly 4 key=value lines (%s)" % sorted(values))
for key in expected_keys:
    if not values[key]:
        fail("empty %s in unity/versions.env" % key)

if values["UNITY_CLI"] != cli_version:
    fail("UNITY_CLI pin %s != unity --version %s" % (values["UNITY_CLI"], cli_version))

project_version = os.path.join(game, "ProjectSettings", "ProjectVersion.txt")
if not os.path.exists(project_version):
    fail("missing " + project_version)
version_data = {}
for raw in open(project_version, encoding="utf-8"):
    if ":" in raw:
        key, value = raw.split(":", 1)
        version_data[key.strip()] = value.strip()
editor_version = version_data.get("m_EditorVersion")
if editor_version != values["UNITY_EDITOR"]:
    fail("ProjectVersion m_EditorVersion %r != UNITY_EDITOR %r" % (editor_version, values["UNITY_EDITOR"]))
with_revision = version_data.get("m_EditorVersionWithRevision")
if with_revision and not with_revision.startswith(values["UNITY_EDITOR"]):
    fail("ProjectVersion revision %r does not start with %r" % (with_revision, values["UNITY_EDITOR"]))

if values["BUILD_TARGET"] != "StandaloneLinux64":
    fail("BUILD_TARGET %r is not the pinned StandaloneLinux64" % values["BUILD_TARGET"])

manifest_path = os.path.join(game, "Packages", "manifest.json")
lock_path = os.path.join(game, "Packages", "packages-lock.json")
if not os.path.exists(manifest_path):
    fail("missing " + manifest_path)
if not os.path.exists(lock_path):
    fail("missing " + lock_path)

try:
    manifest = json.load(open(manifest_path, encoding="utf-8"))
    lock = json.load(open(lock_path, encoding="utf-8"))
except Exception as exc:
    fail("package JSON is invalid: %s" % exc)

deps = manifest.get("dependencies") or {}
required = {
    "com.unity.inputsystem": "1.20.1",
    "com.unity.render-pipelines.universal": "17.6.0",
    "com.unity.test-framework": "1.8.0",
    "com.unity.pipeline": "1.0.1",
    "com.unity.2d.common": "15.0.0",
    "com.unity.ugui": "2.6.0",
}
for package, version in required.items():
    actual = deps.get(package)
    if actual != version:
        fail("manifest %s is %r, expected %s" % (package, actual, version))

lock_deps = lock.get("dependencies") or {}
for package, version in deps.items():
    if package not in lock_deps:
        fail("lock is missing manifest dependency " + package)
    locked = lock_deps[package].get("version")
    if locked != version:
        fail("lock/manifest mismatch for %s: manifest %s, lock %s" % (package, version, locked))

lock_hash = hashlib.sha256(open(lock_path, "rb").read()).hexdigest()
if lock_hash != values["PACKAGES_LOCK"]:
    fail("PACKAGES_LOCK pin %s != packages-lock.json %s" % (values["PACKAGES_LOCK"], lock_hash))

project_settings = os.path.join(game, "ProjectSettings", "ProjectSettings.asset")
if not os.path.exists(project_settings):
    fail("missing " + project_settings)
text = open(project_settings, encoding="utf-8", errors="replace").read()
input_handlers = re.findall(r"^\s*activeInputHandler:\s*(\S+)\s*$", text, re.MULTILINE)
if not input_handlers or any(value != "1" for value in input_handlers):
    fail("ProjectSettings activeInputHandler must be 1 (Input System only); legacy input mode rejected, got %r" %
         input_handlers)

print("check_toolchain: OK cli=%s editor=%s target=%s packages_lock=%s" %
      (cli_version, editor_version, values["BUILD_TARGET"], lock_hash))
PY
