#!/usr/bin/env bash
# Phase 0.2 trial harness. Docs-only baseline; dry-run by default.
# Creates a pinned docs-only tarball, controlled env, streaming transcript,
# output-gap/repeat/exit stalls, leak audit, and manifests. No real pilot here.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR_ARG=""
PROMPT=""
AGENT_CMD=""
REV="HEAD"
ALLOW_DIRTY=0
DRY_RUN=1
STALL_GAP=120
NETWORK_MODE="model"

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
    --out-dir)
      OUT_DIR_ARG="${2:-}"
      shift 2 2>/dev/null || shift 1
      ;;
    --stall-gap)
      STALL_GAP="${2:-120}"
      shift 2 2>/dev/null || shift 1
      ;;
    --network)
      NETWORK_MODE="${2:-model}"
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
      echo "usage: scripts/trial.sh [--rev <rev>] [--out-dir <dir>] [--stall-gap <s>] [--network model|isolated] [--dry-run | --agent <cmd>] [--allow-dirty]"
      echo "  default: docs-only dry-run against HEAD; no agent is launched"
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
case "$NETWORK_MODE" in
  model | isolated) ;;
  *)
    echo "ERROR: --network must be model or isolated" >&2
    exit 2
    ;;
esac
case "$STALL_GAP" in
  *[!0-9]* | "")
    echo "ERROR: --stall-gap must be a positive integer" >&2
    exit 2
    ;;
esac

if [ -n "$OUT_DIR_ARG" ]; then
  case "$OUT_DIR_ARG" in
    /*) OUT_DIR="$OUT_DIR_ARG" ;;
    *) OUT_DIR="$REPO_ROOT/$OUT_DIR_ARG" ;;
  esac
else
  OUT_DIR="$REPO_ROOT/trials/phase0"
fi
PROMPT="$OUT_DIR/PROMPT.txt"
CANONICAL_TARBALL="$OUT_DIR/tarball.tar.gz"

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

# Seed a fresh HOME with only CLI auth/editor config, keyring, terms, and the
# agent provider config/key needed to reach the model endpoint.
mkdir -p "$TRIAL_HOME/.config/unityhub" "$TRIAL_HOME/.local/share" "$TRIAL_HOME/.config/opencode"
for name in accounts.db accounts.db-shm accounts.db-wal cli-editor-targets.json cli-install.json user-settings.json; do
  if [ -e "$HOME/.config/unityhub/$name" ]; then
    cp -a "$HOME/.config/unityhub/$name" "$TRIAL_HOME/.config/unityhub/$name"
  fi
done
for name in opencode.jsonc opendesign-key; do
  if [ -e "$HOME/.config/opencode/$name" ]; then
    cp -a "$HOME/.config/opencode/$name" "$TRIAL_HOME/.config/opencode/$name"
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
# Seed only the agent provider config/key, never the global skills tree.
if [ -d "$HOME/.config/opencode" ]; then
  mkdir -p "$TRIAL_HOME/.config/opencode"
  for name in opencode.jsonc opendesign-key; do
    if [ -e "$HOME/.config/opencode/$name" ]; then
      cp -a "$HOME/.config/opencode/$name" "$TRIAL_HOME/.config/opencode/$name"
    fi
  done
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

# Probe network: keep Unity CLI probes loopback-isolated when possible. The
# agent network is a separate choice (model egress in model mode).
PROBE_NETWORK="none"
if command -v unshare >/dev/null 2>&1 && unshare -Urn sh -c 'ip link set lo up' >/dev/null 2>&1; then
  PROBE_NETWORK="unshare-net-loopback"
elif command -v bwrap >/dev/null 2>&1 && bwrap --unshare-net --dev-bind / / true >/dev/null 2>&1; then
  PROBE_NETWORK="bwrap-net"
fi

run_probe_isolated() {
  if [ "$PROBE_NETWORK" = "unshare-net-loopback" ]; then
    unshare -Urn sh -c 'ip link set lo up 2>/dev/null; exec "$@"' sh env -i "${ENV_VARS[@]}" "$@"
  elif [ "$PROBE_NETWORK" = "bwrap-net" ]; then
    bwrap --unshare-net --dev-bind / / env -i "${ENV_VARS[@]}" "$@"
  else
    env -i "${ENV_VARS[@]}" "$@"
  fi
}

# Docs-only agent surface: UNITY.md, unity/*.md, specs/pilot0.json only.
mapfile -t UNITY_MD < <(git -C "$REPO_ROOT" ls-tree -r --name-only "$REV_SHA" -- unity | grep -E '^unity/[^/]+\.md$')
if [ "${#UNITY_MD[@]}" -eq 0 ]; then
  echo "ERROR: no unity/*.md files at $REV_SHA" >&2
  exit 1
fi
RAW_TARBALL="$WORK/tarball.tar.gz"
git -C "$REPO_ROOT" archive --format=tar.gz --prefix=repo/ \
  --output="$RAW_TARBALL" "$REV_SHA" -- UNITY.md specs/pilot0.json "${UNITY_MD[@]}"

TARBALL_SHA="$(sha256sum "$RAW_TARBALL" | awk '{print $1}')"
TARBALL_BYTES="$(wc -c <"$RAW_TARBALL" | tr -d ' ')"
HASHED_TARBALL="$OUT_DIR/tarball-$TARBALL_SHA.tar.gz"
if [ -e "$HASHED_TARBALL" ]; then
  echo "ERROR: $HASHED_TARBALL already exists; refusing to overwrite a hash-named tarball" >&2
  echo "Use a different --rev/--out-dir or remove the artifact explicitly." >&2
  exit 3
fi
cp "$RAW_TARBALL" "$HASHED_TARBALL"
cp "$RAW_TARBALL" "$CANONICAL_TARBALL"

cat >"$PROMPT" <<'EOF'
You are in a docs-only checkout containing UNITY.md, unity/*.md, and
specs/pilot0.json.

Attempt the 60-second vertical slice described there: move, collect five
cells, avoid the hazard, win or lose, and restart. There is no `make verify`
yet; this is a baseline attempt, not an acceptance run.

Record every missing gate, ambiguity, and stall in your transcript. Do not
claim done; stop at 30-45 minutes or when blocked. Leave the slice runnable
and inspectable if you get that far.

Work autonomously. Do not modify existing documentation, and do not use cloud
services or MCP servers.
EOF

# Leak audit: docs-only scope, forbidden planning paths, PII, and skills.
EXTRACT="$WORK/extract"
mkdir -p "$EXTRACT"
tar -xzf "$RAW_TARBALL" -C "$EXTRACT"
CHECKOUT="$EXTRACT/repo"
if [ ! -d "$CHECKOUT" ]; then
  echo "ERROR: extracted checkout missing repo/" >&2
  exit 1
fi
tar -tzf "$RAW_TARBALL" >"$WORK/entries.txt"
PII_PATTERN='gmail|zuluzain|zain zulu|13470013056141|~/.grok|Skills installed|OpenCode'
PII_HITS="$(grep -RInEi "$PII_PATTERN" "$CHECKOUT" 2>/dev/null || true)"
FORBIDDEN_HITS="$(
  {
    grep -E '^repo/(docs|artifacts|trials|refs|\.git|Library|Builds|Logs)(/|$)' "$WORK/entries.txt" || true
    grep -E '^repo/(Makefile|scripts/|unity/versions\.env)$' "$WORK/entries.txt" || true
  } | sort -u
)"
REQUIRED_MISSING=""
for required in repo/UNITY.md repo/unity/environment.md repo/specs/pilot0.json; do
  if ! grep -qxF "$required" "$WORK/entries.txt"; then
    REQUIRED_MISSING="$REQUIRED_MISSING$required "
  fi
done
if ! grep -qE '^repo/unity/[^/]+\.md$' "$WORK/entries.txt"; then
  REQUIRED_MISSING="${REQUIRED_MISSING}unity/*.md "
fi

python3 - "$WORK" "$OUT_DIR" "$TARBALL_SHA" "$TARBALL_BYTES" "$REV_SHA" "$PROBE_NETWORK" \
  "$NETWORK_MODE" "$PII_PATTERN" "$PII_HITS" "$FORBIDDEN_HITS" "$REQUIRED_MISSING" "$DRY_RUN" \
  "$AGENT_CMD" "$PROMPT" "$STALL_GAP" <<'PY'
import datetime
import json
import pathlib
import sys

work = pathlib.Path(sys.argv[1])
out_dir = pathlib.Path(sys.argv[2])
tarball_sha = sys.argv[3]
tarball_bytes = int(sys.argv[4])
rev_sha = sys.argv[5]
probe_network = sys.argv[6]
network_mode = sys.argv[7]
pii_pattern = sys.argv[8]
pii_hits_raw = sys.argv[9]
forbidden_raw = sys.argv[10]
required_missing = sys.argv[11].split()
dry_run = sys.argv[12] == "1"
agent_cmd = sys.argv[13]
prompt_path = pathlib.Path(sys.argv[14])
stall_gap = sys.argv[15]

entries = (work / "entries.txt").read_text().splitlines()
pii_hits = [line for line in pii_hits_raw.splitlines() if line.strip()]
forbidden = [line for line in forbidden_raw.splitlines() if line.strip()]
leak_status = "pass" if not pii_hits and not forbidden and not required_missing else "fail"
leak = {
    "mode": "docs-only",
    "status": leak_status,
    "tarball_sha256": tarball_sha,
    "entries": len(entries),
    "forbidden_prefixes": ["docs/", "artifacts/", "trials/", "refs/", ".git/", "Library/", "Builds/", "Logs/", "Makefile", "scripts/", "unity/versions.env"],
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

agent_network = (
    "remote model endpoint allowed for agent egress"
    if network_mode == "model"
    else "isolated loopback only"
)
env_description = {
    "mode": "docs-only",
    "env_mode": "env -i",
    "network_mode": network_mode,
    "agent_network": agent_network,
    "probe_network": probe_network,
    "model_path": "agent process runs against the extracted docs-only checkout; remote model egress is allowed in model mode and is not claimed network-off"
    if network_mode == "model"
    else "agent and probes run in unshare netns with loopback only; local/loopback model required",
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
        "mode": "docs-only",
        "revision": rev_sha,
        "tarball": f"tarball-{tarball_sha}.tar.gz",
        "tarball_sha256": tarball_sha,
        "tarball_bytes": tarball_bytes,
        "prompt": str(prompt_path),
        "checkout": "extracted pinned tarball",
        "network_mode": network_mode,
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
    "detector": "output-gap",
    "gap_seconds": int(stall_gap),
    "mode": "docs-only",
    "stall_ids": [],
    "stalls": [],
    "complete": True,
    "note": "No agent run yet; agent runs replace this file with streamed stalls.",
}
(out_dir / "stalls.json").write_text(json.dumps(stalls, indent=2) + "\n")
print(f"leak_audit={leak_status} entries={len(entries)}")
print(f"tarball_sha256={tarball_sha}")
print(f"tarball_bytes={tarball_bytes}")
print(f"network_mode={network_mode} probe_network={probe_network}")
PY

# Probe the controlled env before agent work. Probes are loopback-isolated when possible.
PROBE_OUT="$WORK/probe-version.out"
PROBE_ERR="$WORK/probe-version.err"
cd "$CHECKOUT"
set +e
run_probe_isolated unity --version >"$PROBE_OUT" 2>"$PROBE_ERR"
PROBE_VERSION_EXIT=$?
run_probe_isolated unity auth status --format json >"$WORK/probe-auth.out" 2>"$WORK/probe-auth.err"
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
        "mode": "docs-only",
        "command": "unity --version",
        "cwd": "extracted tarball",
        "exit": version_exit,
        "output": (work / "probe-version.out").read_text().strip()[:200],
    },
    {
        "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "event": "env_probe",
        "mode": "docs-only",
        "command": "unity auth status --format json",
        "cwd": "extracted tarball",
        "exit": auth_exit,
        "state": auth_state,
        "stderr": (work / "probe-auth.err").read_text().strip()[:400],
    },
]
if dry_run:
    events.append(
        {
            "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "event": "dry_run",
            "mode": "docs-only",
            "cwd": "extracted tarball",
            "command": None,
        }
    )
with (out_dir / "transcript.jsonl").open("a") as handle:
    for event in events:
        handle.write(json.dumps(event, ensure_ascii=False) + "\n")

print(f"env_probe version_exit={version_exit} auth_exit={auth_exit} auth_state={auth_state}")
PY

AGENT_EXIT=0
if [ "$DRY_RUN" -eq 0 ]; then
  env -i "${ENV_VARS[@]}" python3 "$REPO_ROOT/scripts/stream_runner.py" \
    --command "$AGENT_CMD" \
    --cwd "$CHECKOUT" \
    --transcript "$OUT_DIR/transcript.jsonl" \
    --stalls "$OUT_DIR/stalls.json" \
    --exit-file "$WORK/agent.exit" \
    --gap-seconds "$STALL_GAP" \
    --network "$NETWORK_MODE" \
    --trial-mode docs-only
  RUNNER_EXIT=$?
  if [ -f "$WORK/agent.exit" ]; then
    AGENT_EXIT="$(cat "$WORK/agent.exit")"
  else
    AGENT_EXIT="$RUNNER_EXIT"
  fi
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
    "mode": "docs-only",
    "note": "no agent launched",
}
with (out_dir / "transcript.jsonl").open("a") as handle:
    handle.write(json.dumps(event, ensure_ascii=False) + "\n")
PY
fi

# Manifest metadata and checksums.
python3 - "$OUT_DIR" "$REV_SHA" "$TARBALL_SHA" "$TARBALL_BYTES" "$NETWORK_MODE" "$AGENT_EXIT" <<'PY'
import datetime
import json
import pathlib
import sys

out_dir = pathlib.Path(sys.argv[1])
rev_sha = sys.argv[2]
tarball_sha = sys.argv[3]
tarball_bytes = int(sys.argv[4])
network_mode = sys.argv[5]
agent_exit = int(sys.argv[6])
manifest = {
    "mode": "docs-only",
    "revision": rev_sha,
    "tarball": f"tarball-{tarball_sha}.tar.gz",
    "tarball_sha256": tarball_sha,
    "tarball_bytes": tarball_bytes,
    "prompt": "PROMPT.txt",
    "network_mode": network_mode,
    "agent_exit": agent_exit,
    "created_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
}
(out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY

cd "$OUT_DIR"
sha256sum "tarball-$TARBALL_SHA.tar.gz" tarball.tar.gz PROMPT.txt transcript.jsonl \
  stalls.json leak-audit.json controlled-env.json manifest.json >manifest.sha256
sha256sum -c manifest.sha256 >/dev/null

printf 'mode=docs-only\n'
printf 'revision=%s\n' "$REV_SHA"
printf 'tarball=%s\n' "$HASHED_TARBALL"
printf 'tarball_canonical=%s\n' "$CANONICAL_TARBALL"
printf 'tarball_sha256=%s\n' "$TARBALL_SHA"
printf 'tarball_bytes=%s\n' "$TARBALL_BYTES"
printf 'prompt=%s\n' "$PROMPT"
printf 'checkout=%s\n' "$CHECKOUT"
printf 'network_mode=%s\n' "$NETWORK_MODE"
printf 'probe_network=%s\n' "$PROBE_NETWORK"
printf 'transcript=%s/transcript.jsonl\n' "$OUT_DIR"
printf 'stalls=%s/stalls.json\n' "$OUT_DIR"
printf 'leak_audit=%s/leak-audit.json\n' "$OUT_DIR"
printf 'manifest=%s/manifest.sha256\n' "$OUT_DIR"
printf 'agent_exit=%s\n' "$AGENT_EXIT"
