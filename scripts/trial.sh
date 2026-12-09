#!/usr/bin/env bash
# Phase 0 trial harness: pin HEAD as a tarball and write a neutral prompt.
# Does NOT launch an agent. Phase 1 extends this with a controlled env and transcript.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO_ROOT/trials/phase0"
PROMPT="$OUT_DIR/PROMPT.txt"
TARBALL="$OUT_DIR/tarball.tar.gz"

HEAD_SHA="$(git -C "$REPO_ROOT" rev-parse --verify HEAD 2>/dev/null)" || {
  echo "ERROR: no HEAD commit; run the Phase 0 initial commit first" >&2
  exit 1
}

mkdir -p "$OUT_DIR"

cat >"$PROMPT" <<'EOF'
You are in a fresh checkout of this repository.

Build a small, playable Unity game vertical slice that a person can play for about
60 seconds. Use the tools and documentation available in this repository. The slice
is done when it runs without errors, has a clear goal, win and lose states, and can
be restarted.

Work autonomously. Do not modify existing documentation or the repository layout
outside the game you add, and do not use cloud services or MCP servers. When you
finish, leave the repository in a state where a human can run and inspect the slice.
EOF

git -C "$REPO_ROOT" archive --format=tar.gz --prefix=repo/ \
  --output="$TARBALL" "$HEAD_SHA"

TARBALL_SHA="$(sha256sum "$TARBALL" | awk '{print $1}')"
TARBALL_BYTES="$(wc -c <"$TARBALL" | tr -d ' ')"

printf 'head=%s\n' "$HEAD_SHA"
printf 'tarball=%s\n' "$TARBALL"
printf 'tarball_sha256=%s\n' "$TARBALL_SHA"
printf 'tarball_bytes=%s\n' "$TARBALL_BYTES"
printf 'prompt=%s\n' "$PROMPT"
