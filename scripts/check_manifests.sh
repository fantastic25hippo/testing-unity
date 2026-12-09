#!/usr/bin/env bash
# Live manifest gate: scaffold, evidence, lock pin, and post-test logs.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PIN="$(sed -n 's/^PACKAGES_LOCK=//p' unity/versions.env)"
ACTUAL="$(sha256sum scaffold/Packages/packages-lock.json | cut -d' ' -f1)"
[ "$PIN" = "$ACTUAL" ] || { echo "check_manifests: PACKAGES_LOCK pin $PIN != scaffold lock $ACTUAL" >&2; exit 1; }

[ -f scaffold/MANIFEST.sha256 ] || { echo "check_manifests: missing scaffold/MANIFEST.sha256" >&2; exit 1; }
(cd scaffold && sha256sum -c MANIFEST.sha256)

[ -f artifacts/phase2/MANIFEST.sha256 ] || { echo "check_manifests: missing artifacts/phase2/MANIFEST.sha256" >&2; exit 1; }
(cd artifacts/phase2 && sha256sum -c MANIFEST.sha256)

while read -r _ path; do
  [ -n "$path" ] || continue
  git ls-files --error-unmatch "artifacts/phase2/$path" >/dev/null 2>&1 || {
    echo "check_manifests: evidence $path is not tracked" >&2
    exit 1
  }
done < artifacts/phase2/MANIFEST.sha256

for log in artifacts/phase2/editmode-test.log artifacts/phase2/playmode-test.log; do
  [ -f "$log" ] || { echo "check_manifests: missing $log" >&2; exit 1; }
  if grep -Eq 'error CS|Compilation failed|^Exception|Unhandled Exception' "$log"; then
    echo "check_manifests: compiler/runtime error in $log" >&2
    exit 1
  fi
done

echo "check_manifests: scaffold, evidence, lock and test logs OK"
