#!/usr/bin/env bash
# Whole-tree scope gate for a game run.
#
# A run may change only games/<slug>/**. Everything else is the frozen harness:
# any worktree edit, index-only (staged) edit, deletion, untracked file,
# ignored file, non-H index flag (assume-unchanged/skip-worktree), or symlink
# that escapes the game tree fails this gate. The check is a union of git's
# tracked/worktree/staged/untracked/ignored views and a filesystem walk, so an
# ignored, staged, or force-added harness path cannot hide.
#
# Usage:
#   scripts/check_scope.sh --game games/<slug> [--repo <repo>] [--baseline <ref>]
#
# `--baseline` (or SCOPE_BASELINE) pins the frozen harness commit. It defaults
# to HEAD, which still catches every uncommitted harness edit; a trial runner
# that allows commits should pass the stage-freeze SHA so a committed harness
# edit is also caught.
set -euo pipefail

usage() {
  echo "usage: check_scope.sh --game games/<slug> [--repo <repo>] [--baseline <ref>]" >&2
  exit 2
}

fail() {
  echo "GATE S1 FAIL: check_scope: $*" >&2
  exit 1
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="${SCOPE_REPO:-$REPO_ROOT}"
GAME=""
BASELINE="${SCOPE_BASELINE:-HEAD}"

while [ $# -gt 0 ]; do
  case "$1" in
    --game) [ $# -ge 2 ] || usage; GAME="$2"; shift 2 ;;
    --repo) [ $# -ge 2 ] || usage; REPO="$2"; shift 2 ;;
    --baseline) [ $# -ge 2 ] || usage; BASELINE="$2"; shift 2 ;;
    -h|--help) usage ; exit 0 ;;
    *) echo "check_scope: unknown argument: $1" >&2; usage ;;
  esac
done

[ -n "$GAME" ] || usage
[ -d "$GAME" ] || fail "game directory does not exist: $GAME"
[ -d "$REPO" ] || fail "repo directory does not exist: $REPO"

GAME_ABS="$(realpath -m -- "$GAME")"
REPO_ABS="$(realpath -m -- "$REPO")"

git -C "$REPO_ABS" rev-parse --git-dir >/dev/null 2>&1 || \
  fail "repo has no git metadata; a scope gate needs tracked/untracked/ignored state ($REPO_ABS)"
git -C "$REPO_ABS" rev-parse --verify "$BASELINE^{commit}" >/dev/null 2>&1 || \
  fail "baseline ref does not resolve to a commit: $BASELINE"
BASELINE_SHA="$(git -C "$REPO_ABS" rev-parse "$BASELINE^{commit}")"
HEAD_SHA="$(git -C "$REPO_ABS" rev-parse HEAD 2>/dev/null || true)"

case "$GAME_ABS" in
  "$REPO_ABS"/*) GAME_REL="${GAME_ABS#"$REPO_ABS"/}" ;;
  *) fail "game $GAME_ABS is outside repo $REPO_ABS" ;;
esac
case "$GAME_REL" in
  games/*/*) fail "game must be exactly games/<slug>/ (got $GAME_REL)" ;;
  games/*) ;;
  *) fail "game must live under games/<slug>/ (got $GAME_REL); only that tree may change" ;;
esac
SLUG="${GAME_REL#games/}"
[ -n "$SLUG" ] || fail "empty slug in $GAME_REL"

in_scope() {
  case "$1" in
    "$GAME_REL"|"$GAME_REL"/*) return 0 ;;
    *) return 1 ;;
  esac
}

out_of_scope() {
  local path="$1" why="$2"
  fail "out-of-scope $why: $path (only $GAME_REL/** may change; harness is frozen at $BASELINE_SHA)"
}

# Tracked tree at the baseline. Any existing file outside the game must be in
# this set; tracked files are allowed to exist, but any change to them is
# caught below.
declare -A TRACKED=()
while IFS= read -r -d '' path; do
  TRACKED["$path"]=1
done < <(git -C "$REPO_ABS" ls-files -z)

# 1. Tracked changes (staged and unstaged) against the pinned harness commit.
# --no-renames keeps a harness->game rename visible as a delete plus an add.
while IFS= read -r -d '' path; do
  [ -n "$path" ] || continue
  in_scope "$path" || out_of_scope "$path" "tracked change"
done < <(git -C "$REPO_ABS" diff --name-only -z --no-renames "$BASELINE_SHA" --)

# 1b. Index-only (staged) changes: `git diff <commit>` compares the commit to
# the working tree; if the worktree was restored after staging, the edit is
# invisible there. The cached view closes that gap.
while IFS= read -r -d '' path; do
  [ -n "$path" ] || continue
  in_scope "$path" || out_of_scope "$path" "staged change"
done < <(git -C "$REPO_ABS" diff --cached --name-only -z --no-renames "$BASELINE_SHA" --)

# 1c. Index flags: assume-unchanged/skip-worktree can hide a harness edit from
# status/diff. Reject any non-H flag outside the game.
while IFS= read -r -d '' entry; do
  [ -n "$entry" ] || continue
  flag="${entry%% *}"
  path="${entry#* }"
  case "$flag" in
    H) ;;
    *) in_scope "$path" || fail "non-H index flag ($flag): $path (only $GAME_REL/** may change)" ;;
  esac
done < <(git -C "$REPO_ABS" ls-files -v -z)

# 2. Untracked files (excluding ignored) and ignored files. `--ignored` with
# --exclude-standard is explicit: a game may keep Library/Builds, but an
# ignored harness path is still a harness edit.
while IFS= read -r -d '' path; do
  [ -n "$path" ] || continue
  in_scope "$path" || out_of_scope "$path" "untracked file"
done < <(git -C "$REPO_ABS" ls-files --others --exclude-standard -z)

while IFS= read -r -d '' path; do
  [ -n "$path" ] || continue
  in_scope "$path" || out_of_scope "$path" "ignored file"
done < <(git -C "$REPO_ABS" ls-files --others --ignored --exclude-standard -z)

# 3. Filesystem backstop: every regular file/symlink outside .git and the game
# tree must already be tracked at the baseline commit. This catches residue
# that a git view can miss (nested/global ignore oddities, renamed worktrees).
while IFS= read -r -d '' path; do
  [ -n "$path" ] || continue
  rel="${path#"$REPO_ABS"/}"
  in_scope "$rel" && continue
  [ -n "${TRACKED["$rel"]+yes}" ] || out_of_scope "$rel" "filesystem file"
done < <(find "$REPO_ABS" \( -name .git -o -path "$GAME_ABS" \) -prune -o \
  \( -type f -o -type l \) -print0)

# 4. A game must not smuggle a symlink back into the harness or outside the
# repo; the allowlist is a real subtree, not a redirect.
while IFS= read -r -d '' link; do
  [ -n "$link" ] || continue
  target="$(realpath -m -- "$link")"
  case "$target" in
    "$GAME_ABS"|"$GAME_ABS"/*) ;;
    *) fail "game symlink escapes $GAME_REL/: ${link#"$GAME_ABS"/} -> $target" ;;
  esac
done < <(find "$GAME_ABS" -type l -print0)

echo "GATE S1 PASS: scope confined to $GAME_REL/**; harness at $BASELINE_SHA unchanged (HEAD ${HEAD_SHA:-none})"
