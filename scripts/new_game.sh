#!/usr/bin/env bash
# Copy the zero-gameplay scaffold plus the brief into games/<slug>/.
# No Library, Builds, Logs, UserSettings or IDE project files are copied.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SLUG="${1:-}"

usage() {
  echo "usage: make new SLUG=<lowercase-slug>" >&2
  exit 2
}

if [[ ! "$SLUG" =~ ^[a-z][a-z0-9-]{1,30}$ ]]; then
  echo "new: invalid slug '$SLUG' (lowercase letters, digits, dash; 2-31 chars)" >&2
  exit 2
fi

SPEC="$REPO_ROOT/specs/$SLUG.json"
SCAFFOLD="$REPO_ROOT/scaffold"
DEST="$REPO_ROOT/games/$SLUG"

[ -f "$SPEC" ] || { echo "new: missing spec $SPEC" >&2; exit 2; }
[ -d "$SCAFFOLD" ] || { echo "new: missing scaffold $SCAFFOLD" >&2; exit 2; }
[ ! -e "$DEST" ] || { echo "new: $DEST already exists" >&2; exit 2; }

python3 - "$SPEC" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception as exc:
    raise SystemExit(f"new: invalid JSON in {sys.argv[1]}: {exc}")
if not isinstance(data, dict) or not data:
    raise SystemExit(f"new: {sys.argv[1]} must be a non-empty JSON object")
PY

mkdir -p "$DEST"
tar -C "$SCAFFOLD" \
  --exclude='./Library' \
  --exclude='./Builds' \
  --exclude='./Logs' \
  --exclude='./UserSettings' \
  --exclude='./*.csproj' \
  --exclude='./*.sln' \
  -cf - . | tar -C "$DEST" -xf -

cp "$SPEC" "$DEST/spec.json"

python3 - "$DEST/ProjectSettings/ProjectSettings.asset" "$SLUG" <<'PY'
import re, sys
path, slug = sys.argv[1], sys.argv[2]
text = open(path).read()
new = re.sub(r'^(\s*productName:\s*).*$', lambda m: m.group(1) + slug, text, count=1, flags=re.M)
if new == text:
    raise SystemExit("new: productName not found in ProjectSettings.asset")
open(path, "w").write(new)
PY

FILE_COUNT="$(find "$DEST" -type f | wc -l | tr -d ' ')"
ACCEPTANCE_SHA="$(sha256sum "$DEST/Assets/Tests/PlayMode/AcceptanceTests.cs" | cut -d' ' -f1)"
LIBRARY_PRESENT="$([ -e "$DEST/Library" ] && echo yes || echo no)"
BUILDS_PRESENT="$([ -e "$DEST/Builds" ] && echo yes || echo no)"

echo "new: created $DEST"
echo "new: files=$FILE_COUNT acceptance_sha256=$ACCEPTANCE_SHA library=$LIBRARY_PRESENT builds=$BUILDS_PRESENT"
