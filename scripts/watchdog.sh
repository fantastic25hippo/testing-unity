#!/usr/bin/env bash
# Read-only 15-minute watchdog. Logs one snapshot; marks DEVIATION for sibling worktrees,
# a Unity Editor outside this scaffold, or a leftover Phase 2 patch/apply process.
# It never edits the repo, spawns agents, or starts Unity.
set -uo pipefail

REPO="/home/sahil/Desktop/games/AI(games)/testing-unity"
LOG="$REPO/artifacts/phase2/watchdog.log"
mkdir -p "$(dirname "$LOG")"

ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
worktrees="$(git -C "$REPO" worktree list 2>/dev/null | wc -l | tr -d ' ')"
dirty="$(git -C "$REPO" status --porcelain=v1 2>/dev/null | wc -l | tr -d ' ')"
unity="$(ps -eo args 2>/dev/null | grep -E 'Unity -projectpath|bee_backend' | grep -v grep | wc -l | tr -d ' ')"
foreign="$(ps -eo args 2>/dev/null | grep 'Unity -projectpath' | grep -v "$REPO/scaffold" | grep -v grep | wc -l | tr -d ' ')"
leftover="$(ps -eo args 2>/dev/null | grep -E 'phase2-sibling|phase2-main\.patch|git apply' | grep -v grep | wc -l | tr -d ' ')"

deviation=""
[ "$worktrees" -ne 1 ] && deviation="$deviation worktrees=$worktrees"
[ "$foreign" -ne 0 ] && deviation="$deviation foreign-unity=$foreign"
[ "$leftover" -ne 0 ] && deviation="$deviation leftover-phase2=$leftover"

if [ -n "$deviation" ]; then
  printf '%s worktrees=%s dirty=%s unity=%s DEVIATION:%s\n' \
    "$ts" "$worktrees" "$dirty" "$unity" "$deviation" >>"$LOG"
else
  printf '%s worktrees=%s dirty=%s unity=%s ok\n' \
    "$ts" "$worktrees" "$dirty" "$unity" >>"$LOG"
fi
