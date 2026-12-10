#!/usr/bin/env bash
# Live manifest gate: scaffold, Phase 2.1 evidence, Phase 2.2 evidence, lock
# pin, post-test logs, and redacted tokens in tracked evidence.
#
# Phase 2.2's top-level MANIFEST.sha256 is orchestrator-owned and generated
# after the merge; when it exists it is verified live and every entry must be
# tracked by git. The 2.1 checks below are unchanged.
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

# Phase 2.2 evidence manifest. It is generated after the merge; before that it
# is absent by design, so skip rather than fail. Once present, every listed
# file must hash-match and be tracked, exactly like Phase 2.1 evidence.
if [ -f artifacts/phase2.2/MANIFEST.sha256 ]; then
  git ls-files --error-unmatch artifacts/phase2.2/MANIFEST.sha256 >/dev/null 2>&1 || {
    echo "check_manifests: artifacts/phase2.2/MANIFEST.sha256 is not tracked" >&2
    exit 1
  }
  (cd artifacts/phase2.2 && sha256sum -c MANIFEST.sha256)
  while read -r _ path; do
    [ -n "$path" ] || continue
    git ls-files --error-unmatch "artifacts/phase2.2/$path" >/dev/null 2>&1 || {
      echo "check_manifests: phase 2.2 evidence $path is not tracked" >&2
      exit 1
    }
  done < artifacts/phase2.2/MANIFEST.sha256

  # No tracked phase 2.2 evidence may sit outside the manifest. The manifest
  # itself is the only unlisted file allowed.
  python3 - "$REPO_ROOT" <<'PY'
import pathlib
import subprocess
import sys

repo = pathlib.Path(sys.argv[1])
listed = {"artifacts/phase2.2/" + line.split("  ", 1)[1].strip()
          for line in (repo / "artifacts/phase2.2/MANIFEST.sha256").read_text().splitlines()
          if "  " in line}
tracked = {value.decode() for value in subprocess.run(
    ["git", "-C", str(repo), "ls-files", "-z", "--", "artifacts/phase2.2"],
    stdout=subprocess.PIPE).stdout.split(b"\0") if value}
extras = sorted(tracked - listed -
                {"artifacts/phase2.2/MANIFEST.sha256"})
if extras:
    for path in extras[:20]:
        print("check_manifests: tracked phase 2.2 evidence not in MANIFEST.sha256: " +
              path, file=sys.stderr)
    if len(extras) > 20:
        print("check_manifests: ... {} more unlisted files".format(len(extras) - 20),
              file=sys.stderr)
    sys.exit(1)
PY
fi

# Raw token values must never be tracked anywhere. Flags may appear in prose
# and in already-redacted logs as a standalone flag followed by [REDACTED]; a
# token-shaped value on the same line or the next non-empty line fails the
# gate. The scanner never prints the value it found.
python3 - "$REPO_ROOT" <<'PY'
import pathlib
import re
import subprocess
import sys

repo = pathlib.Path(sys.argv[1])
flag_re = re.compile(r"(?:--?accessToken|--?hubSessionId)")
files = subprocess.run(["git", "-C", str(repo), "ls-files", "-z"],
                       text=False, stdout=subprocess.PIPE).stdout.split(b"\0")


def looks_raw(value):
    value = value.strip().strip("\"'")
    if not value or "[REDACTED]" in value:
        return False
    if value[0] in "`/*_<[-":
        return False
    token = value.split()[0]
    if token.lower() in ("and", "or", "flags", "values", "text", "raw"):
        return False
    if token.endswith((".", ",", ":", ";")):
        return False
    return len(token) >= 8 and bool(re.search(r"[A-Za-z0-9]", token))


hits = []
for raw_path in files:
    if not raw_path:
        continue
    path = repo / raw_path.decode()
    try:
        lines = path.read_text(errors="replace").splitlines()
    except OSError:
        continue
    for index, line in enumerate(lines):
        for match in flag_re.finditer(line):
            tail = line[match.end():]
            if not tail:
                rest = ""  # standalone flag; the value is on the next line
            elif tail.startswith("="):
                rest = tail.lstrip("=").strip()
            elif tail.startswith(":"):
                rest = tail[1:].strip()
            elif tail[:1].isspace():
                rest = tail.strip()
            else:
                continue  # prose such as `-accessToken`/`-hubSessionId`
            if rest:
                if looks_raw(rest):
                    hits.append((raw_path.decode(), index + 1, match.group(0)))
                continue
            for next_line in lines[index + 1:index + 3]:
                value = next_line.strip()
                if not value:
                    continue
                if value.startswith("-") and flag_re.search(value):
                    break
                if looks_raw(value):
                    hits.append((raw_path.decode(), index + 1, match.group(0)))
                break

for path, line, flag in hits:
    print("check_manifests: raw {} text in {}:{} (value withheld; redact before committing)".format(
        flag, path, line), file=sys.stderr)
if hits:
    sys.exit(1)
PY

echo "check_manifests: scaffold, Phase 2.1/2.2 evidence, lock, logs and token redaction OK"
