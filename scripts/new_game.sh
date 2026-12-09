#!/usr/bin/env bash
# Copy the zero-gameplay scaffold plus the brief into games/<slug>/.
# Copies only tracked scaffold files; verifies the AC template against the scaffold manifest,
# re-checks the copy, and makes the game copy read-only at copy time.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SLUG="${1:-}"
SPEC_IN="${SPEC:-}"

usage() {
  echo "usage: make new SLUG=<lowercase-slug> [SPEC=<spec.json>]" >&2
  exit 2
}

if [[ ! "$SLUG" =~ ^[a-z][a-z0-9-]{1,30}$ ]]; then
  echo "new: invalid slug '$SLUG' (lowercase letters, digits, dash; 2-31 chars)" >&2
  exit 2
fi

SPEC="$SPEC_IN"
if [ -z "$SPEC" ]; then
  SPEC="$REPO_ROOT/specs/$SLUG.json"
fi
case "$SPEC" in
  /*) ;;
  *) SPEC="$REPO_ROOT/$SPEC" ;;
esac

SCAFFOLD="$REPO_ROOT/scaffold"
DEST="$REPO_ROOT/games/$SLUG"
MANIFEST="$SCAFFOLD/Assets/Tests/PlayMode/AC-MANIFEST.json"
TEMPLATE_REL="Assets/Tests/PlayMode/AcceptanceTests.cs"
SIDECAR_REL="$TEMPLATE_REL.sha256"

[ -f "$SPEC" ] || { echo "new: missing spec $SPEC" >&2; exit 2; }
[ -d "$SCAFFOLD" ] || { echo "new: missing scaffold $SCAFFOLD" >&2; exit 2; }
[ -f "$MANIFEST" ] || { echo "new: missing $MANIFEST" >&2; exit 2; }
[ ! -e "$DEST" ] || { echo "new: $DEST already exists" >&2; exit 2; }

python3 - "$SPEC" "$MANIFEST" "$SLUG" <<'PY'
import json, sys
spec_path, manifest_path, slug = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    spec = json.load(open(spec_path))
    manifest = json.load(open(manifest_path))
except Exception as exc:
    raise SystemExit(f"new: invalid JSON: {exc}")
if not isinstance(spec, dict) or not spec:
    raise SystemExit(f"new: {spec_path} must be a non-empty JSON object")
if spec.get("slug") != slug:
    raise SystemExit(f"new: spec slug {spec.get('slug')!r} does not match {slug!r}")
manifest_by_id = {a["id"]: a["means"] for a in manifest.get("acceptance", [])}
spec_by_id = {}
for item in spec.get("acceptance") or []:
    if not isinstance(item, dict) or "id" not in item or "check" not in item:
        raise SystemExit("new: spec acceptance entries need id and check")
    spec_by_id[item["id"]] = item["check"]
if set(spec_by_id) != set(manifest_by_id):
    raise SystemExit(f"new: acceptance IDs diverge from AC-MANIFEST: {sorted(spec_by_id)} vs {sorted(manifest_by_id)}")
for sid, means in manifest_by_id.items():
    if spec_by_id[sid] != means:
        raise SystemExit(f"new: {sid} check {spec_by_id[sid]!r} != AC-MANIFEST {means!r}")
PY

EXPECTED="$(cut -d' ' -f1 "$SCAFFOLD/$SIDECAR_REL")"
ACTUAL="$(sha256sum "$SCAFFOLD/$TEMPLATE_REL" | cut -d' ' -f1)"
[ -n "$EXPECTED" ] || { echo "new: empty $SIDECAR_REL" >&2; exit 2; }
[ "$EXPECTED" = "$ACTUAL" ] || { echo "new: AcceptanceTests sidecar mismatch" >&2; exit 2; }
MANIFEST_HASH="$(awk -v f="$TEMPLATE_REL" '$2 == f {print $1}' "$SCAFFOLD/MANIFEST.sha256")"
[ "$MANIFEST_HASH" = "$EXPECTED" ] || { echo "new: AcceptanceTests not bound by scaffold MANIFEST" >&2; exit 2; }

git -C "$SCAFFOLD" ls-files -z >/dev/null 2>&1 || {
  echo "new: scaffold is not tracked; commit or stage it first" >&2
  exit 2
}
SOURCE_COUNT="$(git -C "$SCAFFOLD" ls-files -z | tr -cd '\0' | wc -c | tr -d ' ')"
mkdir -p "$DEST"
git -C "$SCAFFOLD" ls-files -z | tar -C "$SCAFFOLD" --null -T - -cf - | tar -C "$DEST" -xf -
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

# The copied scaffold manifest must reflect the productName rewrite, or a
# in-game `sha256sum -c` would fail before any gameplay work starts.
python3 - "$DEST/MANIFEST.sha256" "$DEST/ProjectSettings/ProjectSettings.asset" <<'PY'
import hashlib, sys
manifest, target = sys.argv[1], sys.argv[2]
with open(target, "rb") as handle:
    digest = hashlib.sha256(handle.read()).hexdigest()
lines = open(manifest).read().splitlines()
path = "ProjectSettings/ProjectSettings.asset"
updated = []
for line in lines:
    parts = line.split()
    if len(parts) >= 2 and parts[1] == path:
        updated.append(f"{digest}  {path}")
    else:
        updated.append(line)
if not any(line.split()[1:2] == [path] for line in updated):
    raise SystemExit("new: manifest entry for ProjectSettings.asset not found")
open(manifest, "w").write("\n".join(updated) + "\n")
PY

COPY_HASH="$(sha256sum "$DEST/$TEMPLATE_REL" | cut -d' ' -f1)"
[ "$COPY_HASH" = "$EXPECTED" ] || { echo "new: copied AcceptanceTests hash mismatch" >&2; exit 2; }
chmod 0444 "$DEST/$TEMPLATE_REL"
MODE="$(stat -c '%a' "$DEST/$TEMPLATE_REL")"
[ "$MODE" = "444" ] || { echo "new: copied AcceptanceTests mode is $MODE, expected 444" >&2; exit 2; }

DEST_COUNT="$(find "$DEST" -type f | wc -l | tr -d ' ')"
[ "$DEST_COUNT" -eq $((SOURCE_COUNT + 1)) ] || {
  echo "new: copied $DEST_COUNT files, expected $((SOURCE_COUNT + 1))" >&2
  exit 2
}

SPEC_SHA="$(sha256sum "$SPEC" | cut -d' ' -f1)"
echo "new: created $DEST"
echo "new: files=$DEST_COUNT tracked_source=$SOURCE_COUNT acceptance_sha256=$COPY_HASH spec_sha256=$SPEC_SHA product=$SLUG library=no builds=no"
