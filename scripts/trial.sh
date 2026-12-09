#!/usr/bin/env bash
# Phase 0.1 trial harness. Dry-run by default; does not launch a real pilot.
# Creates a pinned agent-surface tarball, a neutral prompt, a controlled env,
# transcript.jsonl, stalls.json, leak-audit.json, and manifest.sha256.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO_ROOT/trials/phase0"
PROMPT="$OUT_DIR/PROMPT.txt"
CANONICAL_TARBALL="$OUT_DIR/tarball.tar.gz"

AGENT_CMD=""
REV="HEAD"
ALLOW_DIRTY=0
DRY_RUN=1

while [ $# -gt 0 ]; do
  case "$1" in
    --agent)
      AGENT_CMD="${2:-}"
      DRY_RUN=0
      shift 2 2>/dev/null || shift 1
      ;;
    --rev)
      REV="${2:-HEAD}"
      shift 2 2>/dev/null || shift 1
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --allow-dirty)
      ALLOW_DIRTY=1
      shift
      ;;
    -h | --help)
      echo "usage: scripts/trial.sh [--rev <rev>] [--dry-run | --agent <cmd>] [--allow-dirty]"
      echo "  default: dry-run against HEAD; no agent is launched"
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [ -z "$AGENT_CMD" ] && [ "$DRY_RUN" -eq 0 ]; then
  echo "ERROR: --agent needs a command" >&2
  exit 2
fi

REV_SHA="$(git -C "$REPO_ROOT" rev-parse --verify "$REV^{commit}" 2>/dev/null)" || {
  echo "ERROR: revision '$REV' does not resolve to a commit" >&2
  exit 1
}

if [ "$ALLOW_DIRTY" -eq 0 ]; then
  DIRTY="$(git -C "$REPO_ROOT" status --porcelain=v1 --untracked-files=normal)"
  if [ -n "$DIRTY" ]; then
    echo "ERROR: tracked/untracked changes present; commit or use --allow-dirty" >&2
    echo "$DIRTY" >&2
    exit 1
  fi
fi

mkdir -p "$OUT_DIR"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/unity-trial.XXXXXX")" || exit 1
TRIAL_HOME="$WORK/home"
TRIAL_TMP="$WORK/tmp"
mkdir -p "$TRIAL_HOME" "$TRIAL_TMP"
chmod 700 "$TRIAL_HOME"

cleanup() {
  rm -rf "$WORK"
}
trap cleanup EXIT

# Seed a fresh HOME with only CLI auth/editor config, keyring, and Editor terms.
mkdir -p "$TRIAL_HOME/.config/unityhub" "$TRIAL_HOME/.local/share"
for name in accounts.db accounts.db-shm accounts.db-wal cli-editor-targets.json cli-install.json user-settings.json; do
  if [ -e "$HOME/.config/unityhub/$name" ]; then
    cp -a "$HOME/.config/unityhub/$name" "$TRIAL_HOME/.config/unityhub/$name"
  fi
done
if [ -d "$HOME/.config/unityhub/external-modules" ]; then
  cp -a "$HOME/.config/unityhub/external-modules" "$TRIAL_HOME/.config/unityhub/external-modules"
fi
if [ -d "$HOME/.local/share/keyrings" ]; then
  cp -a "$HOME/.local/share/keyrings" "$TRIAL_HOME/.local/share/keyrings"
fi
if [ -d "$HOME/.local/share/unity3d" ]; then
  cp -a "$HOME/.local/share/unity3d" "$TRIAL_HOME/.local/share/unity3d"
fi

# Network: only licensing/loopback. Prefer an unprivileged network namespace.
NETWORK_ISOLATION="none"
if command -v unshare >/dev/null 2>&1 && unshare -Urn sh -c 'ip link set lo up' >/dev/null 2>&1; then
  NETWORK_ISOLATION="unshare-net-loopback"
fi
if [ "$NETWORK_ISOLATION" = "none" ] && command -v bwrap >/dev/null 2>&1 && bwrap --unshare-net --dev-bind / / true >/dev/null 2>&1; then
  NETWORK_ISOLATION="bwrap-net"
fi

ENV_VARS=(
  "HOME=$TRIAL_HOME"
  "PATH=$PATH"
  "DISPLAY=${DISPLAY:-}"
  "XAUTHORITY=${XAUTHORITY:-}"
  "XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-}"
  "DBUS_SESSION_BUS_ADDRESS=${DBUS_SESSION_BUS_ADDRESS:-}"
  "TMPDIR=$TRIAL_TMP"
  "LANG=C.UTF-8"
)

run_isolated() {
  if [ "$NETWORK_ISOLATION" = "unshare-net-loopback" ]; then
    unshare -Urn sh -c 'ip link set lo up 2>/dev/null; exec "$@"' sh env -i "${ENV_VARS[@]}" "$@"
  elif [ "$NETWORK_ISOLATION" = "bwrap-net" ]; then
    bwrap --unshare-net --dev-bind / / --chdir "$REPO_ROOT" env -i "${ENV_VARS[@]}" "$@"
  else
    env -i "${ENV_VARS[@]}" "$@"
  fi
}

# Pinned agent surface only. docs/, artifacts/, trials/, refs/, .git are absent.
RAW_TARBALL="$WORK/tarball.tar.gz"
git -C "$REPO_ROOT" archive --format=tar.gz --prefix=repo/ \
  --output="$RAW_TARBALL" "$REV_SHA" -- UNITY.md unity specs/pilot0.json

TARBALL_SHA="$(sha256sum "$RAW_TARBALL" | awk '{print $1}')"
TARBALL_BYTES="$(wc -c <"$RAW_TARBALL" | tr -d ' ')"
rm -f "$OUT_DIR"/tarball-*.tar.gz
HASHED_TARBALL="$OUT_DIR/tarball-$TARBALL_SHA.tar.gz"
cp "$RAW_TARBALL" "$HASHED_TARBALL"
cp "$RAW_TARBALL" "$CANONICAL_TARBALL"

cat >"$PROMPT" <<'EOF'
You are in a fresh checkout of this repository.

Read UNITY.md first, then specs/pilot0.json. Build the 60-second playable vertical
slice described there: move, collect five cells, avoid the hazard, win or lose,
and restart. Use only the tools and documentation in the checkout.

Work autonomously. Do not modify existing documentation or the repository layout
outside the game you add, and do not use cloud services or MCP servers. When you
finish, leave the repository in a state where a human can run and inspect the slice.
EOF

# Leak audit: forbidden paths, required surface, and PII in file contents.
EXTRACT="$WORK/extract"
mkdir -p "$EXTRACT"
tar -xzf "$RAW_TARBALL" -C "$EXTRACT"
CHECKOUT="$EXTRACT/repo"
if [ ! -d "$CHECKOUT" ]; then
  echo "ERROR: extracted checkout missing repo/" >&2
  exit 1
fi
tar -tzf "$RAW_TARBALL" >"$WORK/entries.txt"
PII_PATTERN='gmail|zuluzain|zain zulu|13470013056141'
PII_HITS="$(grep -RInEi "$PII_PATTERN" "$EXTRACT" 2>/dev/null || true)"
FORBIDDEN_HITS="$(grep -E '^repo/(docs|artifacts|trials|refs|\.git|Library|Builds|Logs)/' "$WORK/entries.txt" || true)"
REQUIRED_MISSING=""
for required in repo/UNITY.md repo/unity/environment.md repo/unity/versions.env repo/specs/pilot0.json; do
  if ! grep -qxF "$required" "$WORK/entries.txt"; then
    REQUIRED_MISSING="$REQUIRED_MISSING$required "
  fi
done
if ! grep -qE '^repo/unity/[^/]+\.md$' "$WORK/entries.txt"; then
  REQUIRED_MISSING="${REQUIRED_MISSING}unity/*.md "
fi

python3 - "$WORK" "$OUT_DIR" "$TARBALL_SHA" "$TARBALL_BYTES" "$REV_SHA" "$NETWORK_ISOLATION" \
  "$PII_PATTERN" "$PII_HITS" "$FORBIDDEN_HITS" "$REQUIRED_MISSING" "$DRY_RUN" "$AGENT_CMD" "$PROMPT" <<'PY'
import datetime
import json
import os
import pathlib
import sys

work = pathlib.Path(sys.argv[1])
out_dir = pathlib.Path(sys.argv[2])
tarball_sha = sys.argv[3]
tarball_bytes = int(sys.argv[4])
rev_sha = sys.argv[5]
network = sys.argv[6]
pii_pattern = sys.argv[7]
pii_hits_raw = sys.argv[8]
forbidden_raw = sys.argv[9]
required_missing = sys.argv[10].split()
dry_run = sys.argv[11] == "1"
agent_cmd = sys.argv[12]
prompt_path = pathlib.Path(sys.argv[13])

entries = (work / "entries.txt").read_text().splitlines()
pii_hits = [line for line in pii_hits_raw.splitlines() if line.strip()]
forbidden = [line for line in forbidden_raw.splitlines() if line.strip()]
leak_status = "pass" if not pii_hits and not forbidden and not required_missing else "fail"
leak = {
    "status": leak_status,
    "tarball_sha256": tarball_sha,
    "entries": len(entries),
    "forbidden_prefixes": ["docs/", "artifacts/", "trials/", "refs/", ".git/", "Library/", "Builds/", "Logs/"],
    "forbidden_hits": forbidden,
    "pii_pattern": pii_pattern,
    "pii_hits": pii_hits,
    "required_missing": required_missing,
    "checked_files": sum(1 for p in (work / "extract").rglob("*") if p.is_file()),
}
(out_dir / "leak-audit.json").write_text(json.dumps(leak, indent=2) + "\n")
if leak_status != "pass":
    print("LEAK_AUDIT_FAILED: " + json.dumps(leak), file=sys.stderr)
    sys.exit(3)

# Controlled-env description (no secrets, no values for credential material).
env_description = {
    "mode": "env -i",
    "network_isolation": network,
    "checkout": "extracted pinned tarball",
    "home": "fresh temp HOME seeded with CLI accounts.db, editor target/install config, keyrings, unity3d prefs",
    "allowed_vars": ["HOME", "PATH", "DISPLAY", "XAUTHORITY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS", "TMPDIR", "LANG"],
    "excluded": ["global skills", "OptMem", "parent session", "UNITY_* auth overrides", "OPENCODE_*"],
    "credentials": "copied into the temp HOME and deleted with it; never inside the tarball",
}
(out_dir / "controlled-env.json").write_text(json.dumps(env_description, indent=2) + "\n")

event_ts = datetime.datetime.now(datetime.timezone.utc)
events = [
    {
        "ts": event_ts.isoformat(),
        "event": "trial_start",
        "revision": rev_sha,
        "tarball": f"tarball-{tarball_sha}.tar.gz",
        "tarball_sha256": tarball_sha,
        "tarball_bytes": tarball_bytes,
        "prompt": str(prompt_path),
        "checkout": "extracted pinned tarball",
        "dry_run": dry_run,
        "agent": agent_cmd or None,
    },
    {"ts": event_ts.isoformat(), "event": "leak_audit", "status": leak_status, "entries": len(entries)},
    {"ts": event_ts.isoformat(), "event": "controlled_env", **env_description},
]
(out_dir / "transcript.jsonl").write_text(
    "".join(json.dumps(event, ensure_ascii=False) + "\n" for event in events)
)
stalls = {
    "stalls": [],
    "detector": "none",
    "note": "Phase 0.1 records an empty stall list; Phase 1 adds output-gap detection.",
}
(out_dir / "stalls.json").write_text(json.dumps(stalls, indent=2) + "\n")
print(f"leak_audit={leak_status} entries={len(entries)}")
print(f"tarball_sha256={tarball_sha}")
print(f"tarball_bytes={tarball_bytes}")
print(f"network_isolation={network}")
PY

# Probe the controlled env before any agent work. Recorded, not fatal for dry-run.
PROBE_OUT="$WORK/probe-version.out"
PROBE_ERR="$WORK/probe-version.err"
cd "$CHECKOUT"
set +e
run_isolated unity --version >"$PROBE_OUT" 2>"$PROBE_ERR"
PROBE_VERSION_EXIT=$?
run_isolated unity auth status --format json >"$WORK/probe-auth.out" 2>"$WORK/probe-auth.err"
PROBE_AUTH_EXIT=$?
set -e
cd "$REPO_ROOT"
python3 - "$WORK" "$OUT_DIR" "$PROBE_VERSION_EXIT" "$PROBE_AUTH_EXIT" "$DRY_RUN" "$AGENT_CMD" <<'PY'
import datetime
import json
import pathlib
import sys

work = pathlib.Path(sys.argv[1])
out_dir = pathlib.Path(sys.argv[2])
version_exit = int(sys.argv[3])
auth_exit = int(sys.argv[4])
dry_run = sys.argv[5] == "1"
agent_cmd = sys.argv[6]

auth_state = None
try:
    auth = json.loads((work / "probe-auth.out").read_text())
    data = auth.get("data") or {}
    auth_state = {
        "loggedIn": data.get("loggedIn"),
        "sessionState": data.get("sessionState"),
        "mode": data.get("mode"),
    }
except Exception:
    auth_state = None

events = [
    {
        "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "event": "env_probe",
        "command": "unity --version",
        "cwd": "extracted tarball",
        "exit": version_exit,
        "output": (work / "probe-version.out").read_text().strip()[:200],
    },
    {
        "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "event": "env_probe",
        "command": "unity auth status --format json",
        "cwd": "extracted tarball",
        "exit": auth_exit,
        "state": auth_state,
        "stderr": (work / "probe-auth.err").read_text().strip()[:400],
    },
    {
        "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "event": "agent_start" if not dry_run else "dry_run",
        "cwd": "extracted tarball",
        "command": agent_cmd or None,
    },
]
with (out_dir / "transcript.jsonl").open("a") as handle:
    for event in events:
        handle.write(json.dumps(event, ensure_ascii=False) + "\n")

print(f"env_probe version_exit={version_exit} auth_exit={auth_exit} auth_state={auth_state}")
PY

AGENT_EXIT=0
if [ "$DRY_RUN" -eq 0 ]; then
  START_MS="$(date +%s%3N)"
  cd "$CHECKOUT"
  set +e
  run_isolated bash -c "$AGENT_CMD" >"$WORK/agent.out" 2>"$WORK/agent.err"
  AGENT_EXIT=$?
  set -e
  cd "$REPO_ROOT"
  END_MS="$(date +%s%3N)"
  DURATION_MS=$((END_MS - START_MS))
  python3 - "$WORK" "$OUT_DIR" "$AGENT_EXIT" "$DURATION_MS" <<'PY'
import datetime
import json
import pathlib
import sys

work = pathlib.Path(sys.argv[1])
out_dir = pathlib.Path(sys.argv[2])
exit_code = int(sys.argv[3])
duration_ms = int(sys.argv[4])

events = [
    {
        "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "event": "agent_end",
        "cwd": "extracted tarball",
        "exit": exit_code,
        "duration_ms": duration_ms,
    }
]
for stream, name in (("stdout", "agent.out"), ("stderr", "agent.err")):
    for line in (work / name).read_text(errors="replace").splitlines():
        events.append(
            {
                "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "event": stream,
                "line": line[:2000],
            }
        )
with (out_dir / "transcript.jsonl").open("a") as handle:
    for event in events:
        handle.write(json.dumps(event, ensure_ascii=False) + "\n")
PY
else
  python3 - "$OUT_DIR" <<'PY'
import datetime
import json
import pathlib
import sys

out_dir = pathlib.Path(sys.argv[1])
event = {
    "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "event": "dry_run_end",
    "note": "no agent launched",
}
with (out_dir / "transcript.jsonl").open("a") as handle:
    handle.write(json.dumps(event, ensure_ascii=False) + "\n")
PY
fi

# Manifest covers generated evidence, not itself.
cd "$OUT_DIR"
sha256sum "tarball-$TARBALL_SHA.tar.gz" "tarball.tar.gz" PROMPT.txt transcript.jsonl \
  stalls.json leak-audit.json controlled-env.json >manifest.sha256
sha256sum -c manifest.sha256 >/dev/null

printf 'revision=%s\n' "$REV_SHA"
printf 'tarball=%s\n' "$HASHED_TARBALL"
printf 'tarball_canonical=%s\n' "$CANONICAL_TARBALL"
printf 'tarball_sha256=%s\n' "$TARBALL_SHA"
printf 'tarball_bytes=%s\n' "$TARBALL_BYTES"
printf 'prompt=%s\n' "$PROMPT"
printf 'checkout=%s\n' "$CHECKOUT"
printf 'transcript=%s/transcript.jsonl\n' "$OUT_DIR"
printf 'stalls=%s/stalls.json\n' "$OUT_DIR"
printf 'leak_audit=%s/leak-audit.json\n' "$OUT_DIR"
printf 'manifest=%s/manifest.sha256\n' "$OUT_DIR"
printf 'agent_exit=%s\n' "$AGENT_EXIT"
